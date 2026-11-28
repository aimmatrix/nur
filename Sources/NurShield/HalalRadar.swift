// Halal radar: when the user opens a restaurant page (Google Maps, OpenTable, Deliveroo, the restaurant's own
// site…) in the frontmost browser, Nur checks it in the background and pops up with the verdict.
// Reads the page through ScreenShield (Accessibility), so it needs no extension.
import Foundation
import Combine
import NurCore
import os

private let log = Logger(subsystem: "dev.deendevelopers.nur", category: "halal-radar")

@MainActor
public final class HalalRadar: ObservableObject {
    public static let shared = HalalRadar()

    /// UserDefaults key (Bool, default on): pop up while browsing restaurants.
    public static let enabledKey = "halalRadarEnabled"
    /// UserDefaults key ([String]): sites the user asked Nur to stop checking.
    public static let mutedKey = "halalRadarMutedHosts"

    public struct Alert: Identifiable, Equatable {
        public let id = UUID()
        public let page: RestaurantPageContext
        public let verdict: HalalVerdict
    }

    /// The pop-up to show now (NurApp shows it in the island and clears it with `dismiss()`).
    @Published public private(set) var alert: Alert?
    /// The restaurant page in front right now, if any.
    @Published public private(set) var current: RestaurantPageContext?
    /// Being checked right now (for a "Checking…" hint).
    @Published public private(set) var checking: RestaurantPageContext?

    /// The last restaurant page the user had in front, and when (survives Nur's own chat taking focus).
    public private(set) var lastSeen: (page: RestaurantPageContext, at: Date)?
    /// The last browser page of any kind, for the screenshot check's context.
    public private(set) var lastBrowserPage: (page: BrowserPage, at: Date)?

    /// Where the user is, for picking the right branch. NurApp sets it (Salah location).
    public var location: @MainActor () -> (latitude: Double, longitude: Double)? = { nil }

    public var enabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); if !newValue { alert = nil } }
    }

    public var mutedHosts: [String] { UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [] }

    private var bag = Set<AnyCancellable>()
    private var started = false
    private var task: Task<Void, Never>?
    /// key → verdict (nil = "not a restaurant / not found": stay quiet). Kept for an hour.
    private var cache: [String: (verdict: HalalVerdict?, at: Date)] = [:]
    /// Restaurants already announced this session (one pop-up per restaurant).
    private var announced = Set<String>()

    private init() {}

    public func start() {
        guard !started else { return }
        started = true
        ScreenShield.shared.$page
            .removeDuplicates()
            .debounce(for: .seconds(1.2), scheduler: RunLoop.main)
            .sink { [weak self] page in MainActor.assumeIsolated { self?.pageChanged(page) } }
            .store(in: &bag)
    }

    public func dismiss() { alert = nil }

    /// "Don't check this site again".
    public func mute(host: String) {
        var m = mutedHosts
        if !m.contains(host) { m.append(host) }
        UserDefaults.standard.set(m, forKey: Self.mutedKey)
        alert = nil
    }

    public func unmute(host: String) {
        UserDefaults.standard.set(mutedHosts.filter { $0 != host }, forKey: Self.mutedKey)
    }

    /// The restaurant the user was just looking at (within `seconds`), for the screenshot check.
    public func recentRestaurant(within seconds: TimeInterval = 120) -> RestaurantPageContext? {
        if let current { return current }
        guard let l = lastSeen, Date().timeIntervalSince(l.at) < seconds else { return nil }
        return l.page
    }

    /// A verdict already worked out for this restaurant (so the screenshot check need not search again).
    public func cachedVerdict(for page: RestaurantPageContext) -> HalalVerdict? {
        guard let c = cache[page.key], Date().timeIntervalSince(c.at) < 3600 else { return nil }
        return c.verdict
    }

    // MARK: Watching

    private func pageChanged(_ page: BrowserPage?) {
        if let page { lastBrowserPage = (page, Date()) }
        guard let page else { current = nil; return }
        if let ctx = RestaurantPage.detect(url: page.url, title: page.title) {
            consider(ctx, page: page)
            return
        }
        // Not recognisable from the URL and title: read the page and see if it reads like a restaurant's site.
        current = nil
        guard enabled, let host = URL(string: page.url ?? "")?.host, !RestaurantPage.notRestaurantHosts.contains(where: { host.contains($0) }) else { return }
        Task { [weak self] in
            guard let text = await ScreenShield.shared.readPageText(maxChars: 6000) else { return }
            guard let self, ScreenShield.shared.page == page,
                  let ctx = RestaurantPage.detectFromText(url: page.url, title: page.title, text: text) else { return }
            self.consider(ctx, page: page, text: text)
        }
    }

    private func consider(_ found: RestaurantPageContext, page: BrowserPage, text knownText: String? = nil) {
        var ctx = found
        current = ctx
        lastSeen = (ctx, Date())
        guard enabled, !mutedHosts.contains(ctx.host), !announced.contains(ctx.key) else { return }
        if alert?.page.key == ctx.key { return }
        if let c = cache[ctx.key], Date().timeIntervalSince(c.at) < 3600 {
            if let v = c.verdict { present(ctx, v) }
            return
        }
        guard checking?.key != ctx.key else { return }
        task?.cancel()
        checking = ctx
        let loc = location()
        log.notice("checking \(ctx.platform, privacy: .public) page (sure: \(ctx.sure, privacy: .public)): \(ctx.query, privacy: .private)")
        task = Task { [weak self] in
            // What the page says (delivery-app "Halal" tags, menu items). Single-page apps fill in late: retry once.
            var text = knownText
            if text == nil {
                text = await ScreenShield.shared.readPageText(maxChars: 6000)
                if (text?.count ?? 0) < 300 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if ScreenShield.shared.page == page { text = await ScreenShield.shared.readPageText(maxChars: 6000) ?? text }
                }
            }
            if !ctx.sure, let t = text, RestaurantPage.restaurantScore(text: t) >= 8 { ctx.sure = true }
            let v = await HalalChecker.shared.check(page: ctx, pageText: text, latitude: loc?.latitude, longitude: loc?.longitude)
            guard let self, !Task.isCancelled else { return }
            self.cache[ctx.key] = (v, Date())
            if self.checking?.key == ctx.key { self.checking = nil }
            log.notice("verdict for \(ctx.platform, privacy: .public) page: \(v?.level.rawValue ?? "none", privacy: .public)")
            // Only pop up if they are still on that restaurant (or left it in the last minute).
            guard let v, self.current?.key == ctx.key || (self.lastSeen?.page.key == ctx.key && Date().timeIntervalSince(self.lastSeen!.at) < 60) else { return }
            self.present(ctx, v)
        }
    }

    private func present(_ ctx: RestaurantPageContext, _ v: HalalVerdict) {
        guard enabled, !announced.contains(ctx.key) else { return }
        announced.insert(ctx.key)
        alert = Alert(page: ctx, verdict: v)
        switch v.level {
        case .certified where v.isPartial: NurBus.shared.flash(.unsure, seconds: 4)
        case .certified: NurBus.shared.flash(.halal, seconds: 4)
        case .notHalal: NurBus.shared.flash(.notHalal, seconds: 4)
        case .claimsHalal, .unknown: NurBus.shared.flash(.unsure, seconds: 4)
        }
    }

    /// Demo: pop up as if the user had opened this restaurant (Demo menu).
    public func simulate(_ query: String = "Dishoom, Shoreditch", platform: String = "OpenTable") {
        let ctx = RestaurantPageContext(name: query, platform: platform, host: "opentable.co.uk", isPlatform: true)
        announced.remove(ctx.key)
        checking = ctx
        let loc = location()
        Task { [weak self] in
            let v = await HalalChecker.shared.check(query, latitude: loc?.latitude, longitude: loc?.longitude)
            guard let self else { return }
            self.checking = nil
            self.cache[ctx.key] = (v, Date())
            self.present(ctx, v)
        }
    }
}
