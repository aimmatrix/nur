# Nur: architecture and ownership

Nur is a macOS menu-bar app (no Dock icon) that draws an animated cat in a Dynamic-Island-style panel around the
MacBook notch. Product brief: `../BRAINSTORM.md`. Visual design canvas: https://claude.ai/artifact/GcBuu15GenWFsgA5B92HDk
(cream cat, dark ink outline, amber eyes, gold crescent on the forehead, gold glowing tail tip; dark UI, gold accents
#F2B640; fonts Baloo 2 for headings, Nunito for body, with system rounded fonts as fallbacks).

Swift Package at `ai agent/Nur/`, macOS 14+, Swift 6.3 toolchain in Swift 5 language mode. Build: `swift build`.

## Ownership (several agents build in parallel, so edit ONLY the files you own)

| Path | Owner |
|---|---|
| `Package.swift`, `Sources/NurCore/**`, `ARCHITECTURE.md` | orchestrator (ask by appending to "Contract changes" below) |
| `Sources/NurCat/**`, `Sources/NurCatPreview/**`, `design/**` | cat-design agent |
| `Sources/NurSalah/**`, `Tests/NurTests/Salah*` | salah agent |
| `Sources/NurShield/**`, `extension/**`, `Tests/NurTests/Shield*`, `Tests/NurTests/Halal*` | shield agent |
| `Sources/NurApp/**`, `scripts/**`, `README.md`, `Tests/NurTests/App*` | app-shell agent |

`_Placeholder.swift` / placeholder `main.swift` files in your folder are yours to delete.
Do not delete `Tests/NurTests/PlaceholderTests.swift` (orchestrator).

## Shared contracts (`Sources/NurCore/Contracts.swift`)

`NurMood`, `NurOutfit`, `NurAppearance`, `IslandState`, `NurBus` (global observable state: mood, island, appearance,
kidsMode, restingTicker, `flash(_:seconds:)`), `NurAgentTool`, `NurCard`/`NurCardSink`, `PrayerSlot`,
`HalalVerdict`, `NurLLM`/`NurLLMRegistry`, `NurCatProvider`, `NurTheme`.

## Public APIs each module must expose (NurApp wires exactly these)

### NurCat (cat-design agent)
```swift
public struct NurCatView: View {
    public init(mood: NurMood,
                appearance: NurAppearance = .default,
                size: CGFloat = 120,
                gaze: CGPoint? = nil,          // where to look, unit coords: (-1...1, -1...1) relative to the cat; nil = its own choice
                onPet: (() -> Void)? = nil)    // called once per petting stroke (cursor rubbed back and forth over the cat)
}
```

### NurSalah (salah agent)
```swift
@MainActor public final class SalahController: ObservableObject {
    public static let shared: SalahController
    @Published public private(set) var today: [PrayerSlot]
    @Published public private(set) var next: PrayerSlot?
    @Published public private(set) var qiblaBearing: Double      // degrees from true north
    @Published public private(set) var hijriDateText: String     // "17 Jumada al-Akhirah 1448"
    public func start()                                           // call once at launch
    public func simulatePrayer(inSeconds: TimeInterval)           // demo: a fake prayer N seconds from now
    public var tools: [NurAgentTool] { get }
}
public struct SalahSettingsView: View { public init() }
```

### NurShield (shield agent)
```swift
@MainActor public final class ShieldController: ObservableObject {
    public static let shared: ShieldController
    public func start()                                 // starts the local bridge and the screen shield (ScreenShield.shared.start())
    public func simulateBlock()                         // demo: behaves as if the extension blocked a video
    public var tools: [NurAgentTool] { get }
}
public final class HalalChecker: Sendable {
    public static let shared: HalalChecker
    public func check(_ query: String, latitude: Double?, longitude: Double?) async -> HalalVerdict
}
public struct HalalVerdictCard: View { public init(verdict: HalalVerdict) }
public struct ShieldSettingsView: View { public init() }
```
Local bridge: HTTP on `127.0.0.1:47800` (JSON). The shield agent documents its routes in `extension/README.md`.

Screen shield (`Sources/NurShield/ScreenShield/`, no extension needed): `ScreenShield.shared` watches the frontmost
browser (Safari / Chrome / Brave / Arc / Edge) through the Accessibility API, classifies YouTube titles with the same
`ShieldClassifier`, and draws Nur's own non-activating overlay panels just above the browser window. Its warns and
blocks go through `ShieldController.handle(_:)` with `source: "screen"`, so the block log, moods and counts are shared.
Files: `AXBrowser.swift` (AX + window server access), `YouTubeExtractor.swift` (pure: page kind, tiles, geometry),
`ScreenShieldPolicy.swift` (pure: what to cover), `SiteBlocklist.swift` (mirror of `extension/rules.js`),
`ScreenOverlays.swift` (panels + SwiftUI covers / modal), `ScreenShield.swift` (coordinator).

## Contract changes
(Append requests here: who, what, why. The orchestrator applies them.)

- 2026-11-28 orchestrator: `NurCardBox` now has `public init(card:id:)` (asked for by the salah agent report; NurApp uses it).
- 2026-11-28 app-shell agent: (1) please make the parent PIN check public, e.g. `SalahController.shared.verifyParentPIN(_:) -> Bool`
  and `var hasParentPIN: Bool`. NurApp needs it to gate "turn kids mode off"; until then NurApp verifies against the salah
  Keychain item (`app.nur.salah.parent-pin` / `parent`, salt16 + SHA-256) directly, which breaks if that format changes.
  (2) `gaze` convention used by NurApp: SwiftUI orientation, +x right, +y DOWN (matches NurCatView's own cursorGaze).
  (3) optional: add `"NurApp"` to the `NurTests` dependencies so `Tests/NurTests/App*` can `@testable import NurApp`
  (grounding-tool parsing, dhikr counter, ticker formatting). No App tests exist yet because of this.
- 2026-11-28 orchestrator: applied app-shell requests. (1) `SalahController.hasParentPIN` / `verifyParentPIN(_:)` are public (Sources/NurSalah/SalahPublicPIN.swift); NurApp now calls them instead of reading the Keychain item. (2) gaze convention noted: +x right, +y down. (3) `NurApp` added to the `NurTests` dependencies.
- 2026-11-28 orchestrator: added `NurCard.places(title:origin:_:)` and `NearbyPlace` for the nearest-masjid feature.
- 2026-11-28 halal radar: NurShield adds `RestaurantPage` (pure: is this browser page a restaurant, and which),
  `HalalRadar` (watches the new `ScreenShield.page`, checks restaurants in the background, publishes `alert`),
  `HalalChecker.check(page:…)` and `check(screenText:query:…)` (screenshot text as evidence, "On your screen").
  NurApp adds `Island/HalalPeek.swift` (pop-up card, Halal check pane, `HalalPopup`), `Agent/ScreenHalalCheck.swift`
  (screencapture + Vision OCR + optional Claude vision), `IslandGeometry.halalMode`, `IslandModel.PeekPane.halal`,
  `ChatMessage.image`, `ChatStore.showHalal` / `checkScreenForHalal`. No NurCore contract changes.
- 2026-11-28 halal research: `HalalVerdict.partial` / `isPartial` (optional, defaults to false: only some food is
  halal, or pork is served on site). NurShield `HalalResearch.shared.provider` (protocol `HalalResearching`) lets
  NurApp add a research step (`Agent/HalalResearcher.swift`: Parallel search, else Claude web search, then Claude
  weighs the map, the open page's text, the website and the search results). `ScreenShield.readPageText()`.
