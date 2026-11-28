import AppKit
import SwiftUI
import Combine
import NurCore
import NurCat

/// Where the island lives on screen, derived from the notch (or a fallback pill).
struct IslandGeometry: Equatable {
    var screenFrame: CGRect = .zero
    var hasNotch = false
    var notchWidth: CGFloat = 180
    var notchHeight: CGFloat = 32
    /// The break reminder needs a taller peek.
    var breakMode = false
    /// A halal radar pop-up ("Dishoom might not be halal") needs a taller peek too.
    var halalMode = false

    static let peekSize = CGSize(width: 580, height: 172)
    static let expandedSize = CGSize(width: 680, height: 620)
    /// The panel is sized once, big enough for the largest state, so only the SwiftUI shape animates.
    static let panelSize = CGSize(width: 760, height: 660)

    static func detect(_ screen: NSScreen) -> IslandGeometry {
        var g = IslandGeometry(screenFrame: screen.frame)
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            g.hasNotch = true
            g.notchWidth = max(120, screen.frame.width - left.width - right.width)
            g.notchHeight = top
        } else {
            g.hasNotch = false
            g.notchWidth = 130
            g.notchHeight = max(24, NSStatusBar.system.thickness)
        }
        return g
    }

    /// The screen with a notch if there is one, else the main screen.
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func size(for state: IslandState) -> CGSize {
        switch state {
        case .rest: return CGSize(width: notchWidth + 120, height: notchHeight + (hasNotch ? 0 : 2))
        case .peek:
            if breakMode { return CGSize(width: 620, height: 262 + (notchHeight - 32)) }
            if halalMode { return CGSize(width: 620, height: 196 + (notchHeight - 32)) }
            return CGSize(width: Self.peekSize.width, height: Self.peekSize.height + (notchHeight - 32))
        case .expanded: return CGSize(width: Self.expandedSize.width, height: Self.expandedSize.height)
        }
    }

    var panelFrame: CGRect {
        CGRect(x: screenFrame.midX - Self.panelSize.width / 2, y: screenFrame.maxY - Self.panelSize.height,
               width: Self.panelSize.width, height: Self.panelSize.height)
    }

    /// Visible island rect in screen coordinates (AppKit, y up).
    func islandRect(for state: IslandState) -> CGRect {
        let s = size(for: state)
        return CGRect(x: screenFrame.midX - s.width / 2, y: screenFrame.maxY - s.height, width: s.width, height: s.height)
    }

    /// Approximate centre of the cat in screen coordinates, used for gaze.
    func catCenter(for state: IslandState) -> CGPoint {
        let r = islandRect(for: state)
        switch state {
        case .rest: return CGPoint(x: r.minX + 30, y: r.maxY - notchHeight / 2)
        case .peek: return CGPoint(x: r.minX + 24 + 62, y: r.maxY - notchHeight - 62)
        case .expanded: return CGPoint(x: r.minX + 16 + 22, y: r.maxY - notchHeight - 28)
        }
    }
}

/// Island UI state shared by the panel controller and the SwiftUI views.
@MainActor
final class IslandModel: ObservableObject {
    @Published var geometry = IslandGeometry()
    /// What the middle of the peek island shows.
    enum PeekPane { case prayer, qibla, masjids, halal }
    @Published var pane: PeekPane = .prayer
    @Published var dropTargeted = false
    @Published private(set) var dhikrCount = 0

    /// Set by the panel controller; changes go through NurBus.island.
    var onStateRequest: ((IslandState) -> Void)?

    func setState(_ s: IslandState) {
        onStateRequest?(s)
    }

    // MARK: Dhikr (click the cat → one count)

    /// Which dhikr the counter tracks (chosen from the pill's menu; remembered).
    @Published var dhikr: Dhikr = Dhikr.byID(UserDefaults.standard.string(forKey: "dhikrID")) {
        didSet { UserDefaults.standard.set(dhikr.id, forKey: "dhikrID") }
    }
    /// Set when the break reminder is showing in the peek island.
    @Published var breakSuggestion: Dhikr? {
        didSet { geometry.breakMode = breakSuggestion != nil }
    }

    private var phased: Bool { dhikr.phases != nil }
    /// Phased (33×3): 1…33 SubhanAllah, 34…66 Alhamdulillah, 67…99 Allahu Akbar.
    var dhikrPhaseIndex: Int { phased && dhikrCount > 0 ? min(2, (dhikrCount - 1) / 33) : 0 }
    var dhikrPhase: String { dhikr.phases?[dhikrPhaseIndex] ?? dhikr.name }
    var dhikrInPhase: Int { phased ? dhikrCount - dhikrPhaseIndex * 33 : dhikrCount }
    var dhikrPhaseTarget: Int { phased ? 33 : dhikr.target }
    var dhikrPhaseDone: Bool { dhikrInPhase >= dhikrPhaseTarget }
    var dhikrComplete: Bool { dhikrCount >= dhikr.target }

    func pet() {
        if dhikrComplete { dhikrCount = 0 }
        dhikrCount += 1
        NurBus.shared.flash(.purring, seconds: 1.6)
        if dhikrPhaseDone {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        } else {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        if dhikrComplete { NurBus.shared.flash(.prayed, seconds: 3) }
    }

    func choose(_ d: Dhikr) {
        dhikr = d
        dhikrCount = 0
    }

    func resetDhikr() { dhikrCount = 0 }
}

/// Cursor gaze for the cat, kept separate so 30 Hz updates only re-render the cat views.
@MainActor
final class GazeModel: ObservableObject {
    static let shared = GazeModel()
    @Published var gaze: CGPoint?
}

/// The cat wired to live mood, appearance and gaze.
struct LiveCat: View {
    let size: CGFloat
    /// Called on a CLICK on the cat (counts one tasbih). Hovering or stroking only makes it purr.
    var onTap: (() -> Void)?
    @ObservedObject private var bus = NurBus.shared
    @ObservedObject private var gaze = GazeModel.shared

    var body: some View {
        let cat = NurCatView(mood: bus.mood, appearance: bus.appearance, size: size, gaze: gaze.gaze, onPet: nil)
        if let onTap {
            cat.contentShape(Rectangle())
                .onTapGesture { onTap() }
                .help("Click Nur to count tasbih")
        } else {
            cat
        }
    }
}
