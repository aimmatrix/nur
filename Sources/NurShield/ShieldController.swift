// The content shield: owns settings + block log, runs the local bridge, reacts to blocks.
import AppKit
import Foundation
import NurCore

/// Saves shield settings and the block log as JSON in Application Support/Nur.
struct ShieldStore: Sendable {
    let directory: URL

    static var defaultDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["NUR_SHIELD_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Nur", isDirectory: true)
    }

    private var settingsURL: URL { directory.appendingPathComponent("shield-settings.json") }
    private var logURL: URL { directory.appendingPathComponent("shield-log.json") }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }
    private static func decoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    func loadSettings() -> ShieldSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let s = try? Self.decoder().decode(ShieldSettings.self, from: data) else { return ShieldSettings() }
        return s
    }

    func loadLog() -> [ShieldBlockEntry] {
        guard let data = try? Data(contentsOf: logURL),
              let l = try? Self.decoder().decode([ShieldBlockEntry].self, from: data) else { return [] }
        return l
    }

    func save(settings: ShieldSettings) { write(settings, to: settingsURL) }
    func save(log: [ShieldBlockEntry]) { write(log, to: logURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Self.encoder().encode(value) { try? data.write(to: url, options: .atomic) }
    }
}

@MainActor
public final class ShieldController: ObservableObject {
    public static let shared = ShieldController()

    public enum BridgeStatus: Equatable, Sendable {
        case stopped, starting, listening, failed(String)
        public var text: String {
            switch self {
            case .stopped: return "Stopped"
            case .starting: return "Starting…"
            case .listening: return "Listening on 127.0.0.1:47800"
            case .failed(let why): return "Could not start: \(why)"
            }
        }
    }

    @Published public private(set) var settings: ShieldSettings
    @Published public private(set) var log: [ShieldBlockEntry]
    @Published public private(set) var bridgeStatus: BridgeStatus = .stopped
    /// Last time the browser extension talked to the bridge.
    @Published public private(set) var extensionLastSeen: Date?

    let store: ShieldStore
    let classifier: ShieldClassifier
    private let bus: NurBus
    private var server: ShieldBridgeServer?
    private var lastAnimation = Date.distantPast
    private var reactionTask: Task<Void, Never>?
    static let maxLog = 500

    init(store: ShieldStore = ShieldStore(directory: ShieldStore.defaultDirectory),
         classifier: ShieldClassifier = ShieldClassifier(),
         bus: NurBus? = nil) {
        self.store = store
        self.classifier = classifier
        self.bus = bus ?? NurBus.shared
        self.settings = store.loadSettings()
        self.log = store.loadLog()
    }

    // MARK: Public API

    /// Starts the local bridge for the browser extension. Safe to call more than once.
    public func start() {
        // Kids mode is owned by NurApp's settings (PIN-gated) and published on NurBus; the shield only reads it.
        guard server == nil else { return }
        let router = makeRouter()
        let s = ShieldBridgeServer(port: 47800, router: router)
        s.onState = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .stopped: self.bridgeStatus = .stopped
                case .starting: self.bridgeStatus = .starting
                case .listening: self.bridgeStatus = .listening
                case .failed(let why): self.bridgeStatus = .failed(why); self.server = nil
                }
            }
        }
        server = s
        s.start()
        // The built-in screen shield (Accessibility): works in Safari, Chrome, Brave, Arc and Edge, no extension.
        ScreenShield.shared.start()
    }

    /// Demo: behaves exactly as if the extension had blocked a video.
    public func simulateBlock() {
        handle(BridgeEvent(type: "blocked_video", url: "https://www.youtube.com/watch?v=demo",
                           title: "Demo: a video Nur kept away", reason: "Violence / gore (demo)", location: "demo"))
    }

    public var tools: [NurAgentTool] {
        [CheckRestaurantHalalTool(), CheckIngredientsTool(), ShieldStatusTool(), ShieldBlockDomainTool()]
    }

    // MARK: Settings

    public func update(_ mutate: (inout ShieldSettings) -> Void) {
        var s = settings
        mutate(&s)
        s.blockedDomains = Self.cleanDomains(s.blockedDomains)
        s.allowedDomains = Self.cleanDomains(s.allowedDomains)
        s.allowedChannels = Array(NSOrderedSet(array: s.allowedChannels.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })) as? [String] ?? []
        guard s != settings else { return }
        settings = s
        store.save(settings: s)
        Task { await classifier.clearCache() }
    }

    public var kidsMode: Bool { bus.kidsMode }

    public func setKidsMode(_ on: Bool) {
        bus.kidsMode = on
        update { $0.kidsMode = on }
        objectWillChange.send()
    }

    public func setCategory(_ c: ShieldCategory, on: Bool) {
        update { if on { $0.categories.insert(c) } else { $0.categories.remove(c) } }
    }

    /// Adds a domain to the custom block list. Returns the normalized domain, or nil if it is not a domain.
    @discardableResult
    public func blockDomain(_ raw: String) -> String? {
        guard let d = ShieldDomain.normalize(raw) else { return nil }
        update { s in
            if !s.blockedDomains.contains(d) { s.blockedDomains.append(d) }
            s.allowedDomains.removeAll { $0 == d }
        }
        return d
    }

    @discardableResult
    public func allowDomain(_ raw: String) -> String? {
        guard let d = ShieldDomain.normalize(raw) else { return nil }
        update { s in
            if !s.allowedDomains.contains(d) { s.allowedDomains.append(d) }
            s.blockedDomains.removeAll { $0 == d }
        }
        return d
    }

    public func removeBlocked(_ d: String) { update { $0.blockedDomains.removeAll { $0 == d } } }
    public func removeAllowed(_ d: String) { update { $0.allowedDomains.removeAll { $0 == d } } }

    public func clearLog() {
        log = []
        store.save(log: [])
    }

    var bridgeConfig: BridgeConfig { BridgeConfig(settings: settings, kidsMode: bus.kidsMode) }

    public var blocksToday: Int {
        let start = Calendar.current.startOfDay(for: Date())
        return log.filter { $0.date >= start && $0.kind != .warnedVideo }.count
    }

    // MARK: Events

    func handle(_ ev: BridgeEvent) {
        let kind: ShieldBlockEntry.Kind = ShieldBlockEntry.Kind(rawValue: ev.type) ?? .blockedVideo
        let entry = ShieldBlockEntry(kind: kind, url: ev.url.map { String($0.prefix(500)) },
                                     title: ev.title.map { String($0.prefix(200)) },
                                     reason: String((ev.reason?.isEmpty == false ? ev.reason! : "Blocked by the shield").prefix(200)),
                                     location: ev.location ?? (kind == .blockedSite ? "site" : nil),
                                     source: ev.source)
        log.insert(entry, at: 0)
        if log.count > Self.maxLog { log.removeLast(log.count - Self.maxLog) }
        store.save(log: log)
        if kind == .warnedVideo { reactToWarning() } else { react() }
    }

    /// A warning is gentler than a block: one unsure look, no hiss.
    private func reactToWarning() {
        guard Date().timeIntervalSince(lastAnimation) > 4 else { return }
        lastAnimation = Date()
        reactionTask?.cancel()
        bus.flash(.unsure, seconds: 1.8)
    }

    /// Paws over the eyes, then a hiss. Throttled so a feed full of blocked tiles is one reaction.
    private func react() {
        guard Date().timeIntervalSince(lastAnimation) > 4 else { return }
        lastAnimation = Date()
        reactionTask?.cancel()
        bus.flash(.covering, seconds: 1.6)
        reactionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled, let self else { return }
            self.bus.flash(.hiss, seconds: 1.8)
        }
    }

    /// Classifies titles for the screen shield, with the same settings the bridge uses (kids mode included).
    func classifyForScreen(_ items: [ClassifyItem]) async -> [ClassifyResult] {
        var s = settings
        s.kidsMode = bus.kidsMode
        return await classifier.classify(items, settings: s)
    }

    private func markSeen() {
        extensionLastSeen = Date()
    }

    private func makeRouter() -> ShieldRouter {
        let classifier = self.classifier
        return ShieldRouter(
            health: { @MainActor [weak self] in
                BridgeHealth(ok: true, app: "Nur", version: 1, shieldEnabled: self?.settings.enabled ?? false)
            },
            config: { @MainActor [weak self] in
                self?.bridgeConfig ?? BridgeConfig(settings: ShieldSettings(), kidsMode: false)
            },
            classify: { items in
                let settings = await MainActor.run { [weak self] () -> ShieldSettings in
                    guard let self else { return ShieldSettings() }
                    var s = self.settings
                    s.kidsMode = self.bus.kidsMode      // kids mode turns warnings into blocks
                    return s
                }
                return await classifier.classify(items, settings: settings)
            },
            event: { @MainActor [weak self] ev in self?.handle(ev) },
            seen: { @MainActor [weak self] in self?.markSeen() }
        )
    }

    static func cleanDomains(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.compactMap(ShieldDomain.normalize).filter { seen.insert($0).inserted }
    }

    // MARK: Extension folder

    /// Where the unpacked Chrome extension lives (for the settings "how to install" section).
    public nonisolated static var extensionFolder: URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["NUR_EXTENSION_PATH"] { candidates.append(URL(fileURLWithPath: env)) }
        if let res = Bundle.main.resourceURL { candidates.append(res.appendingPathComponent("extension")) }
        // Running from the Swift package: Sources/NurShield/<file>.swift -> package root.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        candidates.append(root.appendingPathComponent("extension"))
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
    }
}
