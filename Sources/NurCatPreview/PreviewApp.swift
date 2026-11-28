import AppKit
@_spi(Preview) import NurCat
import NurCore
import SwiftUI

@main
struct NurCatPreviewApp: App {
    @NSApplicationDelegateAdaptor(PreviewDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Nur Studio") {
            StudioView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1210, height: 850)
        .windowResizability(.contentSize)
    }
}

final class PreviewDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let flag = args.firstIndex(of: "--interaction-sheet"), args.indices.contains(flag + 1) {
            MainActor.assumeIsolated {
                do { try NurCatInteractionSheet.write(to: URL(fileURLWithPath: args[flag + 1])) }
                catch { FileHandle.standardError.write(Data("sheet failed: \(error)\n".utf8)) }
            }
            exit(0)
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private struct StudioView: View {
    @State private var portrait = CommandLine.arguments.contains("--portrait")
    @State private var mood: NurMood = CommandLine.arguments.contains("--idle") ? .idle : .waking
    @State private var idleActivity = CommandLine.arguments.compactMap(NurIdleActivity.init(rawValue:)).first
    @State private var size = CommandLine.arguments.contains("--portrait") ? 400.0 : 320.0
    @State private var fur = NurTheme.cream
    @State private var kitten = false
    @State private var night = false
    @State private var outfit: NurOutfit = .none
    @State private var strokes = 0
    @State private var notchHovered = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let background = NurTheme.notch
    private let panel = Color(red: 0.081, green: 0.073, blue: 0.102)
    private let edge = Color(red: 0.19, green: 0.166, blue: 0.214)
    private let paper = NurTheme.cream
    private let gold = NurTheme.gold
    private let muted = NurTheme.muted
    private let tileSize: CGFloat = 150

    private var appearance: NurAppearance {
        let rgb = NSColor(fur).usingColorSpace(.sRGB) ?? NSColor(red: 0.969, green: 0.941, blue: 0.89, alpha: 1)
        let hex = String(format: "#%02X%02X%02X",
                         Int((rgb.redComponent * 255).rounded()),
                         Int((rgb.greenComponent * 255).rounded()),
                         Int((rgb.blueComponent * 255).rounded()))
        return NurAppearance(fur: hex, kitten: kitten, night: night, outfit: outfit)
    }

    var body: some View {
        VStack(spacing: 0) {
            notch
                .padding(.top, 8)
                .padding(.bottom, 14)

            header
                .padding(.bottom, 19)

            if portrait {
                VStack(spacing: 14) {
                    stage.frame(width: 860)
                    controls.frame(width: 650)
                }
            } else {
                HStack(alignment: .top, spacing: 21) {
                    grid
                    VStack(spacing: 12) {
                        stage
                        controls
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 25)
        .frame(width: 1210, height: 850)
        .background(alignment: .top) {
            ZStack {
                background
                RadialGradient(colors: [gold.opacity(0.067), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 715)
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(paper)
        .preferredColorScheme(.dark)
        .tint(gold)
        .background(CaptureWindowReporter().allowsHitTesting(false))
        .task {
            guard CommandLine.arguments.contains("--reel") else { return }
            for activity in [NurIdleActivity.sleep, .groom, .play] {
                idleActivity = activity
                do { try await Task.sleep(for: .seconds(2.55)) }
                catch { return }
            }
            idleActivity = .sleep
        }
        .onChange(of: portrait) { _, isPortrait in
            size = isPortrait ? 400 : min(340, size)
        }
    }

    private var notch: some View {
        ZStack {
            Capsule().fill(.black)
            Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1)
            HStack {
                NurCatView(mood: notchHovered ? .waking : .idle, appearance: appearance, size: 26)
                    .padding(.leading, 8)
                Spacer()
                Circle().fill(gold.opacity(0.45)).frame(width: 4, height: 4)
                    .padding(.trailing, 12)
            }
        }
        .frame(width: notchHovered ? 172 : 155, height: 30)
        .help("Hover to wake Nur")
        .accessibilityLabel("Simulated MacBook notch")
        .onHover { hover in
            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.79)) {
                notchHovered = hover
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(gold.opacity(0.096))
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(gold.opacity(0.23), lineWidth: 1)
                Text("نور")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(gold)
            }
            .frame(width: 48, height: 48)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Nur Studio")
                    .font(.system(size: 29, weight: .bold, design: .rounded))
                Text("An animated companion for the MacBook notch")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            }

            Spacer()
            Picker("Layout", selection: $portrait) {
                Text("Mood grid").tag(false)
                Text("Portrait").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 174)
        }
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mood library")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(156), spacing: 8), count: 4), spacing: 8) {
                ForEach(NurMood.allCases, id: \.self) { item in
                    Button {
                        mood = item
                    } label: {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(item == mood ? gold.opacity(0.075) : panel)
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(item == mood ? gold.opacity(0.52) : edge, lineWidth: 1)
                            NurCatView(mood: item, appearance: appearance, size: tileSize)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .offset(y: -4)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            Text(item.title)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(item == mood ? gold : muted)
                                .padding(.bottom, 9)
                        }
                        .frame(width: 156, height: 156)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == mood ? .isSelected : [])
                }
            }
        }
        .frame(width: 648)
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 17)
                .fill(RadialGradient(colors: [Color(red: 0.15, green: 0.115, blue: 0.116), panel],
                                     center: .center, startRadius: 15, endRadius: 255))
            RoundedRectangle(cornerRadius: 17)
                .strokeBorder(edge, lineWidth: 1)

            NurCatView(mood: mood, appearance: appearance, size: size, onPet: { strokes += 1 },
                       previewActivity: mood == .idle ? idleActivity : nil)
                .offset(y: -3)

            VStack {
                HStack(alignment: .firstTextBaseline) {
                    Text(mood == .idle ? idleActivity?.title ?? "Idle life" : mood.title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Spacer()
                    Label("\(strokes) \(strokes == 1 ? "stroke" : "strokes")", systemImage: "heart")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(strokes > 0 ? gold : muted)
                }
                Spacer()
                Text("Pet it · click its head, body or tail · flick the cursor nearby to play")
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
            }
            .padding(16)
            .allowsHitTesting(false)
        }
        .frame(height: portrait ? 446 : 430)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Appearance")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button("Reset") {
                    fur = NurTheme.cream
                    kitten = false
                    night = false
                    outfit = .none
                    idleActivity = nil
                    size = portrait ? 400 : 320
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(gold)
            }

            HStack(spacing: 12) {
                Text("Mood").frame(width: 41, alignment: .leading)
                Picker("Mood", selection: $mood) {
                    ForEach(NurMood.allCases, id: \.self) { item in Text(item.title).tag(item) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

                if mood == .idle {
                    Picker("Idle activity", selection: $idleActivity) {
                        Text("Automatic").tag(nil as NurIdleActivity?)
                        ForEach(NurIdleActivity.allCases, id: \.self) { activity in
                            Text(activity.title).tag(Optional(activity))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 12) {
                Text("Size").frame(width: 41, alignment: .leading)
                Slider(value: $size, in: 24...400).accessibilityLabel("Cat size")
                Text("\(Int(size)) px")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
                    .foregroundStyle(muted)
            }

            HStack(spacing: 12) {
                ColorPicker("Fur", selection: $fur, supportsOpacity: false).fixedSize()
                Spacer()
                Toggle("Kitten", isOn: $kitten).toggleStyle(.switch)
                Toggle("Night", isOn: $night).toggleStyle(.switch)
            }

            HStack(spacing: 12) {
                Text("Outfit").frame(width: 41, alignment: .leading)
                Picker("Outfit", selection: $outfit) {
                    Text("None").tag(NurOutfit.none)
                    Text("Kufi").tag(NurOutfit.kufi)
                    Text("Lantern").tag(NurOutfit.lantern)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
        }
        .font(.system(size: 13))
        .padding(16)
        .background(panel, in: RoundedRectangle(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(edge, lineWidth: 1).allowsHitTesting(false) }
    }
}

private extension NurMood {
    var title: String {
        switch self {
        case .prayerSoon: "Prayer soon"
        case .notHalal: "Not halal"
        default: rawValue.capitalized
        }
    }
}

private extension NurIdleActivity {
    var title: String {
        switch self {
        case .sleep: "Sleeping"
        case .groom: "Grooming"
        case .slowBlink: "Slow blinking"
        case .lookAround: "Looking around"
        case .play: "Playing"
        case .chaseTail: "Chasing tail"
        case .knead: "Kneading"
        case .stretch: "Stretching"
        case .yawn: "Yawning"
        case .sit: "Sitting"
        }
    }
}

private struct CaptureWindowReporter: NSViewRepresentable {
    func makeNSView(context: Context) -> Reporter { Reporter() }
    func updateNSView(_ nsView: Reporter, context: Context) {}

    final class Reporter: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard CommandLine.arguments.contains("--report-window") else { return }
            DispatchQueue.main.async { [weak self] in
                guard let window = self?.window, let desktop = NSScreen.screens.first else { return }
                let frame = window.frame
                let screenY = desktop.frame.maxY - frame.maxY
                window.level = .floating
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
                NSApp.activate()
                print("NUR_WINDOW \(window.windowNumber) \(Int(frame.minX)),\(Int(screenY)),\(Int(frame.width)),\(Int(frame.height))")
                fflush(stdout)
            }
        }
    }
}
