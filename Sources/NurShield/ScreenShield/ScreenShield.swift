// The screen shield: the agent itself filters the frontmost browser, no extension needed.
// It reads the page through the Accessibility API (Safari, Chrome, Brave, Arc, Edge), classifies YouTube titles
// with the existing ShieldClassifier and draws its own covers over warned / blocked tiles, watch pages and sites.
import AppKit
import ApplicationServices
import Combine
import NurCore
import os

private let log = Logger(subsystem: "dev.deendevelopers.nur", category: "screen-shield")

/// One read of the frontmost browser window.
struct BrowserSnapshot {
    var pid: pid_t
    var url: String?
    var page: ScreenPage
    var pageTitle: String
    var windowFrame: CGRect
    var viewport: CGRect             // the visible web content, AX coordinates
    var viewportElement: AXUIElement?
    var minimized: Bool
    var windowNumber: Int?
    var videos: [ScreenVideo] = []
    var titleElements: [String: AXUIElement] = [:]
    var playPause: AXUIElement?
    var playPauseTitle = ""
    var watchChannel: String?
    var nodes = 0
}

/// The page in the frontmost browser window, for features that react to what the user is looking at (HalalRadar).
public struct BrowserPage: Equatable, Sendable {
    public var url: String?
    public var title: String
    public var browser: String
}

@MainActor
public final class ScreenShield: ObservableObject {
    public static let shared = ScreenShield()

    /// Whether macOS lets Nur read other apps (System Settings → Privacy & Security → Accessibility).
    @Published public private(set) var accessibilityTrusted = AXIsProcessTrusted()
    /// The browser Nur is watching right now, if one is frontmost.
    @Published public private(set) var watchingBrowser: String?
    /// The page in the frontmost browser window (nil when no browser is in front or it is minimised).
    @Published public private(set) var page: BrowserPage?
    /// Nur has left the island to block something (walking, on a block card, or curled up on a hidden video).
    /// The island shows an empty seat meanwhile.
    @Published public private(set) var catAway = false
    /// A short note for the resting island while Nur is out or just back ("On it", "Covered 2 today").
    @Published public private(set) var islandNote: String?
    private var noteTask: Task<Void, Never>?
    private var demoCover = false

    private let axQueue = DispatchQueue(label: "dev.deendevelopers.nur.screenshield", qos: .userInitiated)
    private let layer = ScreenOverlayLayer()
    private var started = false

    // Browser being watched.
    private var pid: pid_t = 0
    private var kind: BrowserKind?
    private var app: AXUIElement?
    private var observer: AXObserver?
    private var scanTimer: Timer?
    private var trackTimer: Timer?
    private var trustTimer: Timer?
    private var scanning = false
    private var scanAgain = false
    private var lastScan = Date.distantPast
    private var pendingScan: DispatchWorkItem?
    private var noWebAreaCount = 0
    private var snapshot: BrowserSnapshot?

    // Classification + per-session state.
    private var results: [String: ClassifyResult] = [:]
    private var inFlight = Set<String>()
    private var revealed = Set<String>()
    private var logged = Set<String>()
    private var tileModal: PageCover = .none
    private var pausedFor: String?
    private var keyPausedFor: String?
    private var tracked: [String: (element: AXUIElement, video: ScreenVideo)] = [:]
    private var lastTitleFrames: [String: CGRect] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var lastSummary = ""

    private init() {}

    // MARK: Lifecycle

    /// Called from ShieldController.start(). Safe to call more than once.
    public func start() {
        guard !started else { return }
        started = true
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let running = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.frontmostChanged(running) }
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layer.hideAll(); self?.scheduleScan(after: 0.2) }
        }
        layer.onTileTap = { [weak self] key in self?.tileTapped(key) }
        layer.onBack = { [weak self] in self?.goBack() }
        layer.onWatch = { [weak self] in self?.watchAnyway() }
        layer.onAwayChanged = { [weak self] away in
            guard let self else { return }
            self.catAway = away
            if away { self.noteTask?.cancel(); self.islandNote = "On it" } else if self.islandNote == "On it" { self.islandNote = nil }
        }
        layer.onReturned = { [weak self] in self?.showReturnNote() }

        // Settings or kids mode changed: forget verdicts and redraw.
        ShieldController.shared.$settings.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in self?.resetVerdicts() }
        }.store(in: &cancellables)
        NurBus.shared.$kidsMode.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in self?.resetVerdicts() }
        }.store(in: &cancellables)

        trustTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkTrust() }
        }
        log.notice("screen shield started, accessibility trusted: \(self.accessibilityTrusted, privacy: .public)")
        frontmostChanged(NSWorkspace.shared.frontmostApplication)
        if ProcessInfo.processInfo.environment["NUR_DEMO_BLOCK"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.demoSiteBlock() }
        }
    }

    /// Demo: Nur walks out and blocks a pretend site in the middle of the screen (no browser needed).
    /// Go back ends it. Also on launch with NUR_DEMO_BLOCK=1.
    public func demoSiteBlock() {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let w = min(1100, vf.width - 160), h = min(680, vf.height - 140)
        let rect = CGRect(x: vf.midX - w / 2, y: vf.minY + (vf.height - h) / 2 - 20, width: w, height: h)
        demoCover = true
        layer.show(tiles: [], page: .site(host: "spinwin-casino.com", reason: "Gambling"), pageRect: rect,
                   kidsMode: NurBus.shared.kidsMode, above: nil)
        ShieldController.shared.handle(BridgeEvent(type: "blocked_site", url: "https://spinwin-casino.com/",
                                                   title: "spinwin-casino.com", reason: "Gambling (demo)", location: "demo", source: "screen"))
    }

    private func showReturnNote() {
        noteTask?.cancel()
        let n = ShieldController.shared.blocksToday
        islandNote = n > 0 ? "Covered \(n) today" : nil
        noteTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled, let self, !self.catAway else { return }
            self.islandNote = nil
        }
    }

    /// The visible text of the page in the frontmost browser (nil when no browser is in front).
    public func readPageText(maxChars: Int = 8000) async -> String? {
        guard let app, accessibilityTrusted else { return nil }
        let box = UncheckedBox(app)
        return await withCheckedContinuation { cont in
            axQueue.async { cont.resume(returning: AX.pageText(app: box.value, maxChars: maxChars)) }
        }
    }

    /// Opens System Settings → Privacy & Security → Accessibility.
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func checkTrust() {
        let t = AXIsProcessTrusted()
        if t != accessibilityTrusted {
            accessibilityTrusted = t
            log.notice("accessibility trusted changed: \(t, privacy: .public)")
            if t { frontmostChanged(NSWorkspace.shared.frontmostApplication) } else { detach() }
        }
    }

    private func resetVerdicts() {
        results.removeAll(); inFlight.removeAll(); tileModal = .none
        Task { await ShieldController.shared.classifier.clearCache() }
        if let snapshot { apply(snapshot) }
        scheduleScan(after: 0.05)
    }

    private func frontmostChanged(_ running: NSRunningApplication?) {
        // Hide at once; a fresh scan decides what to show for the new frontmost app.
        layer.hideAll()
        guard accessibilityTrusted, let running, let k = BrowserKind.of(bundleID: running.bundleIdentifier) else {
            detach(); return
        }
        if running.processIdentifier != pid { detach(); attach(running, kind: k) }
        watchingBrowser = running.localizedName
        scheduleScan(after: 0)
        startTimers()
    }

    private func attach(_ running: NSRunningApplication, kind k: BrowserKind) {
        pid = running.processIdentifier
        kind = k
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.5)
        app = appEl
        noWebAreaCount = 0
        if k == .chromium { AX.enableChromiumAccessibility(appEl, enhanced: false) }

        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, note, refcon in
            guard let refcon else { return }
            let me = Unmanaged<ScreenShield>.fromOpaque(refcon).takeUnretainedValue()
            let name = note as String
            MainActor.assumeIsolated { me.axNotification(name) }
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowMovedNotification,
                  kAXWindowResizedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                  kAXTitleChangedNotification, kAXLayoutChangedNotification, "AXLoadComplete", kAXFocusedUIElementChangedNotification] {
            AXObserverAddNotification(obs, appEl, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
    }

    private func detach() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
        app = nil; kind = nil; pid = 0
        snapshot = nil
        tracked.removeAll(); lastTitleFrames.removeAll()
        tileModal = .none
        scanTimer?.invalidate(); scanTimer = nil
        trackTimer?.invalidate(); trackTimer = nil
        layer.hideAll()
        watchingBrowser = nil
        page = nil
    }

    private func startTimers() {
        if scanTimer == nil {
            scanTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.scan() }
            }
            scanTimer?.tolerance = 0.2
        }
        if trackTimer == nil {
            trackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.track() }
            }
            trackTimer?.tolerance = 0.02
        }
    }

    private func axNotification(_ name: String) {
        switch name {
        case kAXWindowMiniaturizedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            layer.hideAll(); snapshot = nil; tracked.removeAll()
            scheduleScan(after: 0.1)
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            scheduleScan(after: 0.15)
        default:
            scheduleScan(after: 0.25)
        }
    }

    // MARK: Scanning

    private func scheduleScan(after delay: TimeInterval) {
        pendingScan?.cancel()
        let item = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.scan() } }
        pendingScan = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func scan() {
        guard let app, let kind, accessibilityTrusted else { return }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { layer.hideAll(); return }
        if scanning { scanAgain = true; return }
        scanning = true
        lastScan = Date()
        let pid = self.pid
        let settings = ShieldController.shared.settings
        if kind == .chromium, noWebAreaCount > 0, noWebAreaCount % 3 == 0 {
            AX.enableChromiumAccessibility(app, enhanced: noWebAreaCount >= 6)
        }
        axQueue.async {
            let t0 = Date()
            let snap = Self.takeSnapshot(app: app, pid: pid, filterTiles: settings.enabled)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            if let snap {
                log.debug("scan \(ms, privacy: .public)ms nodes=\(snap.nodes, privacy: .public) videos=\(snap.videos.count, privacy: .public) page=\(snap.page.location, privacy: .public)")
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.scanning = false
                    guard self.pid == pid else { return }
                    if let snap { self.noWebAreaCount = 0; self.apply(snap) } else { self.noWebAreaCount += 1; self.snapshot = nil; self.layer.hideAll() }
                    if self.scanAgain { self.scanAgain = false; self.scheduleScan(after: 0.2) }
                }
            }
        }
    }

    /// Reads the focused browser window (runs on the AX queue).
    nonisolated static func takeSnapshot(app: AXUIElement, pid: pid_t, filterTiles: Bool) -> BrowserSnapshot? {
        guard let win = AX.element(app, kAXFocusedWindowAttribute), let wf = AX.frame(win) else { return nil }
        let minimized = AX.bool(win, kAXMinimizedAttribute)
        guard !minimized else {
            return BrowserSnapshot(pid: pid, url: nil, page: .other, pageTitle: "", windowFrame: wf, viewport: .zero, minimized: true)
        }
        guard let (webEl, vp) = AX.findWebArea(in: win) else { return nil }
        let web = AXNode(webEl)
        let viewport = vp.intersection(wf)
        let page = ScreenPage(url: web.url)
        var snap = BrowserSnapshot(pid: pid, url: web.url, page: page,
                                   pageTitle: YouTubeExtractor.cleanPageTitle(web.title.isEmpty ? web.label : web.title),
                                   windowFrame: wf, viewport: viewport.isNull ? .zero : viewport, minimized: false)
        // Safari: the scroll area is the viewport element; Chromium: the web area itself.
        if let parent = AX.element(webEl, kAXParentAttribute), (AX.value(parent, kAXRoleAttribute) as? String) == "AXScrollArea" {
            snap.viewportElement = parent
        } else {
            snap.viewportElement = webEl
        }
        snap.windowNumber = WindowServer.windowNumber(pid: pid, frame: wf)
        if filterTiles, page.isYouTube, !snap.viewport.isEmpty {
            let scan = YouTubeExtractor.scan(web, visible: snap.viewport)
            snap.nodes = scan.nodes
            snap.videos = YouTubeExtractor.videos(in: scan, page: page, viewport: snap.viewport)
            for v in snap.videos {
                let anchor: ScreenNode? = v.anchorIsTile ? scan.containers[v.id]?.node
                    : scan.links.first(where: { YouTubeExtractor.videoID($0.url)?.id == v.videoID && $0.frame == v.titleFrame })?.node
                if let node = anchor as? AXNode { snap.titleElements[v.id] = node.element }
            }
            if let pp = scan.playPause as? AXNode { snap.playPause = pp.element; snap.playPauseTitle = scan.playPauseTitle }
            if case .youtubeWatch = page { snap.watchChannel = YouTubeExtractor.watchChannel(in: scan, viewport: snap.viewport) }
        }
        return snap
    }

    // MARK: Deciding

    static func key(_ title: String) -> String { title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    private var watchInfo: (id: String, title: String)? {
        guard let s = snapshot else { return nil }
        switch s.page {
        case .youtubeWatch(let id), .youtubeShorts(let id):
            let t = s.pageTitle
            guard !t.isEmpty, t != "YouTube" else { return nil }
            return (id, t)
        default: return nil
        }
    }

    private func apply(_ snap: BrowserSnapshot) {
        if demoCover { return }      // the demo cover stays until its Go back
        let previousURL = snapshot?.url
        snapshot = snap
        let visible = snap.minimized ? nil : BrowserPage(url: snap.url, title: snap.pageTitle, browser: watchingBrowser ?? "")
        if visible != page { page = visible }
        if previousURL != snap.url { tileModal = .none; pausedFor = nil }
        let screens = NSScreen.screens.map { s -> CGRect in
            let primary = NSScreen.screens.first?.frame.height ?? 0
            return CGRect(x: s.frame.minX, y: primary - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        }
        guard !snap.minimized, ScreenGeometry.isOnScreen(snap.windowFrame, screens: screens), !snap.viewport.isEmpty,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == snap.pid else {
            layer.hideAll(); tracked.removeAll(); return
        }
        let settings = ShieldController.shared.settings
        let kids = NurBus.shared.kidsMode

        // Classify what we have not seen yet.
        var wanted: [ClassifyItem] = []
        if let w = watchInfo { wanted.append(ClassifyItem(id: w.id, title: w.title, channel: snap.watchChannel)) }
        if ScreenShieldPolicy.filtersTiles(url: snap.url, settings: settings) {
            wanted += snap.videos.map { ClassifyItem(id: $0.id, title: $0.title, channel: $0.channel) }
        }
        classify(wanted.filter { results[Self.key($0.title)] == nil && !inFlight.contains(Self.key($0.title)) })

        // The whole-page cover.
        let watch = watchInfo.map { w in (id: w.id, title: w.title, result: results[Self.key(w.title)]) }
        var cover = ScreenShieldPolicy.pageCover(url: snap.url, settings: settings, kidsMode: kids, watch: watch,
                                                 revealed: watch.map { revealed.contains(Self.key($0.title)) } ?? false)
        if cover == .none { cover = tileModal }
        handlePageCover(cover, snap: snap, kids: kids)

        // Tile covers (not under a page cover that hides everything anyway).
        var tiles: [ScreenOverlayLayer.Tile] = []
        tracked.removeAll()
        if case .site = cover {} else if case .video(_, _, _, _, false) = cover {} else if ScreenShieldPolicy.filtersTiles(url: snap.url, settings: settings) {
            for v in snap.videos {
                let k = Self.key(v.title)
                guard let style = ScreenShieldPolicy.style(for: results[k], kidsMode: kids, revealed: revealed.contains(k)) else { continue }
                logVideo(v.videoID, title: v.title, result: results[k]!, style: style, location: snap.page.location == "watch" ? "watch" : "feed")
                if let el = snap.titleElements[v.id] { tracked[v.id] = (el, v) }
                if let r = cocoaRect(v.tile, clip: ScreenGeometry.tileClip(viewport: snap.viewport, page: snap.page)) { tiles.append(.init(key: v.id, rect: r, style: style)) }
            }
        }
        let pageRect = cover == .none ? nil : cocoaRect(snap.viewport, clip: snap.viewport)
        let summary = "tiles=\(tiles.count) warn=\(tiles.filter { $0.style == .warn }.count) cover=\(cover == .none ? "none" : (cover.isSite ? "site" : "video"))"
        if summary != lastSummary { lastSummary = summary; log.notice("\(summary, privacy: .public) videos=\(snap.videos.count, privacy: .public)") }
        layer.browserPID = snap.pid
        layer.show(tiles: tiles, page: cover, pageRect: pageRect, kidsMode: kids, above: snap.windowNumber)
        layer.restack(above: snap.windowNumber)
    }

    private func handlePageCover(_ cover: PageCover, snap: BrowserSnapshot, kids: Bool) {
        switch cover {
        case .site(let host, let reason):
            logOnce("site|\(host)", BridgeEvent(type: "blocked_site", url: snap.url, title: host, reason: reason, location: "site", source: "screen"))
        case .video(let id, let title, let reason, let style, let fromTile):
            guard !fromTile else { break }
            if let r = results[Self.key(title)] { logVideo(id, title: title, result: r, style: style, location: snap.page.location) }
            else { logOnce("video|\(Self.key(title))", BridgeEvent(type: style == .block ? "blocked_video" : "warned_video", url: snap.url, title: title, reason: reason, location: snap.page.location, source: "screen")) }
            pause(id: id, snap: snap)
        case .none:
            break
        }
    }

    /// Keeps the video paused while its cover is up: presses the player's Pause button, or sends "k" once.
    private func pause(id: String, snap: BrowserSnapshot) {
        if let pp = snap.playPause {
            if snap.playPauseTitle.hasPrefix("Pause") { axQueue.async { AX.press(pp) } }
            pausedFor = id
        } else if keyPausedFor != id {
            keyPausedFor = id
            AX.sendKey(AX.keyK, to: snap.pid)
        }
    }

    private func logVideo(_ id: String, title: String, result: ClassifyResult, style: CoverStyle, location: String) {
        let type = style == .block ? "blocked_video" : "warned_video"
        logOnce("\(type)|\(Self.key(title))", BridgeEvent(type: type, url: id.hasPrefix("list:") ? "https://www.youtube.com/playlist?list=\(id.dropFirst(5))"
                                                                  : "https://www.youtube.com/watch?v=\(id)", title: title,
                                                       reason: result.reason ?? (style == .block ? "Blocked by the shield" : ShieldRules.newsReason),
                                                       location: location, source: "screen"))
    }

    private func logOnce(_ key: String, _ ev: BridgeEvent) {
        guard logged.insert(key).inserted else { return }
        ShieldController.shared.handle(ev)
    }

    private func classify(_ items: [ClassifyItem]) {
        guard !items.isEmpty else { return }
        var unique: [ClassifyItem] = []
        for i in items where inFlight.insert(Self.key(i.title)).inserted { unique.append(i) }
        guard !unique.isEmpty else { return }
        Task { @MainActor in
            let out = await ShieldController.shared.classifyForScreen(unique)
            let byId = Dictionary(out.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for i in unique {
                let k = Self.key(i.title)
                inFlight.remove(k)
                if let r = byId[i.id] { results[k] = r }
            }
            if let snapshot { apply(snapshot) }
        }
    }

    private func cocoaRect(_ r: CGRect, clip: CGRect) -> CGRect? {
        guard let c = ScreenGeometry.clip(r, to: clip) else { return nil }
        return ScreenGeometry.toCocoa(c, primaryHeight: NSScreen.screens.first?.frame.height ?? 0)
    }

    // MARK: Tracking (scrolling / resizing)

    private func track() {
        guard let snap = snapshot, app != nil, !tracked.isEmpty || layer.isShowingAnything else { return }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == snap.pid else { layer.hideAll(); return }
        let items = tracked
        let vpEl = snap.viewportElement
        axQueue.async {
            var frames: [String: CGRect?] = [:]
            for (id, t) in items { frames[id] = AX.frame(t.element) }
            let vp = vpEl.flatMap(AX.frame)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.applyTracking(frames, viewport: vp, snap: snap) }
            }
        }
    }

    private func applyTracking(_ frames: [String: CGRect?], viewport: CGRect?, snap: BrowserSnapshot) {
        guard snapshot?.pid == snap.pid, let current = snapshot else { return }
        let vp = (viewport ?? current.viewport).intersection(current.windowFrame)
        guard !vp.isNull, !vp.isEmpty else { layer.hideAll(); return }
        var moves: [String: CGRect?] = [:]
        var moved = false
        for (id, f) in frames {
            guard let t = tracked[id] else { continue }
            guard let f, let tile = t.video.tile(followingAnchorAt: f) else { moves[id] = .some(nil); continue }
            if let last = lastTitleFrames[id], last != f { moved = true }
            lastTitleFrames[id] = f
            moves[id] = .some(cocoaRect(tile, clip: ScreenGeometry.tileClip(viewport: vp, page: current.page)))
        }
        layer.move(moves)
        if vp != current.viewport, let r = cocoaRect(vp, clip: vp) { layer.movePage(r) }
        // Scrolling brings new tiles: rescan soon (but not more than ~3 times a second).
        if moved || vp != current.viewport, Date().timeIntervalSince(lastScan) > 0.3 { scheduleScan(after: 0.12) }
    }

    // MARK: Actions

    private func tileTapped(_ id: String) {
        guard let snap = snapshot, let v = snap.videos.first(where: { $0.id == id }) else { return }
        let k = Self.key(v.title)
        guard let r = results[k], let style = ScreenShieldPolicy.style(for: r, kidsMode: NurBus.shared.kidsMode, revealed: revealed.contains(k)) else { return }
        if style == .block { return }      // a block swallows the click
        tileModal = .video(id: id, title: v.title, reason: r.reason ?? ShieldRules.newsReason, style: style, fromTile: true)
        apply(snap)
    }

    private func goBack() {
        if demoCover {
            demoCover = false
            layer.show(tiles: [], page: .none, pageRect: nil, kidsMode: NurBus.shared.kidsMode, above: nil)
            return
        }
        if case .video(_, _, _, _, true) = tileModal {
            tileModal = .none
        } else if pid != 0 {
            AX.sendKey(AX.keyLeftBracket, flags: .maskCommand, to: pid)
        }
        if let snapshot { apply(snapshot) }
        scheduleScan(after: 0.6)
    }

    private func watchAnyway() {
        guard !NurBus.shared.kidsMode else { return }
        if case .video(_, let title, _, .warn, let fromTile) = tileModal, fromTile {
            revealed.insert(Self.key(title)); tileModal = .none
        } else if let w = watchInfo, let r = results[Self.key(w.title)], r.level == .warn {
            revealed.insert(Self.key(w.title))
            if let snap = snapshot, let pp = snap.playPause, snap.playPauseTitle.hasPrefix("Play") { axQueue.async { AX.press(pp) } }
        }
        if let snapshot { apply(snapshot) }
        scheduleScan(after: 0.3)
    }
}

/// Carries an AX element to the AX queue (AXUIElement is thread-safe but not marked Sendable).
struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
