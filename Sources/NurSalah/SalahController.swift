// SalahController: prayer times, the timeline (warning → lock → unlock), exceptions,
// stats, seasons and the resting-island ticker. NurApp calls `start()` once.
import AppKit
import Foundation
import NurCore

@MainActor
public final class SalahController: ObservableObject {
    public static let shared = SalahController()

    @Published public private(set) var today: [PrayerSlot] = []
    @Published public private(set) var next: PrayerSlot?
    @Published public private(set) var qiblaBearing: Double = 119
    @Published public private(set) var hijriDateText: String = ""

    // Internal state (used by the settings view, the lock and the tools).
    @Published private(set) var settings: SalahSettings
    @Published private(set) var stats: SalahStats
    @Published private(set) var exceptions: SalahExceptionState
    @Published public private(set) var latitude: Double
    @Published public private(set) var longitude: Double
    @Published public private(set) var cityName: String
    @Published private(set) var lockModel: SalahLockModel?
    @Published private(set) var deferredKey: String?
    @Published private(set) var isRamadan = false

    let store: SalahStore
    let parentPIN: ParentPIN
    private(set) var dayTimes: DayTimes?
    private(set) var tomorrowTimes: DayTimes?

    private var warned = Set<String>()
    /// Prayers already locked for (day+prayer keys). Saved, so quitting and reopening Nur doesn't lock again.
    private var locked = Set(UserDefaults.standard.stringArray(forKey: "nur.salah.lockedKeys") ?? []) {
        didSet { UserDefaults.standard.set(Array(locked.suffix(20)), forKey: "nur.salah.lockedKeys") }
    }
    private var endReminded = Set<String>()
    private var engine: Timer?
    private var lastTicker = Date.distantPast
    private var lastDeferCheck = Date.distantPast
    private var started = false
    private var jummahNotifiedDay: String?
    private var simulation: Simulation?
    private let overlay = SalahLockOverlay()
    private let hotKey = SalahEscapeHotKey()
    private lazy var location = SalahLocation()

    struct Simulation { var prayer: SalahPrayer; var time: Date; var warned: Bool }

    /// The prayers a lock covers (two when a traveller combines), their day and window end.
    struct Target { var prayers: [SalahPrayer]; var day: String; var windowEnd: Date; var start: Date; var simulated: Bool }

    init(store: SalahStore = SalahStore(), pinStorage: PINStorage = KeychainPINStorage()) {
        self.store = store
        self.parentPIN = ParentPIN(storage: pinStorage)
        let s = store.load(SalahSettings.self, SalahStore.settingsFile) ?? SalahSettings()
        settings = s
        stats = store.load(SalahStats.self, SalahStore.statsFile) ?? SalahStats()
        exceptions = store.load(SalahExceptionState.self, SalahStore.privateFile) ?? SalahExceptionState()
        if !s.useCurrentLocation, let lat = s.manualLatitude, let lon = s.manualLongitude {
            latitude = lat; longitude = lon; cityName = s.manualCityName ?? "your location"
        } else if let lat = s.lastLatitude, let lon = s.lastLongitude {
            latitude = lat; longitude = lon; cityName = s.lastCity ?? "your location"
        } else {
            latitude = PrayerCalculator.londonLatitude; longitude = PrayerCalculator.londonLongitude; cityName = "London"
        }
        recalculate(now: Date())
    }

    // MARK: Public API

    public func start() {
        guard !started else { return }
        started = true
        SalahNotifier.requestAuthorization()
        location.onUpdate = { [weak self] lat, lon, city in self?.locationChanged(lat: lat, lon: lon, city: city) }
        if settings.useCurrentLocation { location.start() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(force: true) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let m = self?.lockModel { self?.overlay.show(model: m) } }
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        engine = t
        tick(force: true)
    }

    /// Demo: a fake prayer (named after the real next one) `seconds` from now, with a 60-second lock.
    public func simulatePrayer(inSeconds seconds: TimeInterval) {
        if !started { start() }
        guard lockModel == nil else { return }
        let now = Date()
        let prayer = nextFard(now: now)?.prayer ?? .maghrib
        simulation = Simulation(prayer: prayer, time: now.addingTimeInterval(max(1, seconds)), warned: false)
        next = PrayerSlot(name: prayer.rawValue, time: now.addingTimeInterval(max(1, seconds)))
        updateTicker(now: now)
    }

    public var tools: [NurAgentTool] {
        [GetPrayerTimesTool(), GetNextPrayerTool(), GetQiblaTool(), SetPrayerExceptionTool(), GetPrayerStatsTool()]
    }

    // MARK: Calculation

    func recalculate(now: Date) {
        let cal = Calendar.current
        guard let t = PrayerCalculator.times(for: now, latitude: latitude, longitude: longitude, settings: settings) else { return }
        dayTimes = t
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        tomorrowTimes = PrayerCalculator.times(for: tomorrow, latitude: latitude, longitude: longitude, settings: settings)
        today = t.slots
        qiblaBearing = PrayerCalculator.qibla(latitude: latitude, longitude: longitude)
        let h = PrayerCalculator.hijri(now)
        hijriDateText = h.text
        isRamadan = h.isRamadan
        updateNext(now: now)
        updateAppearance(now: now)
    }

    var nextFajr: Date { tomorrowTimes?.fajr ?? (dayTimes?.fajr.addingTimeInterval(86_400) ?? Date()) }

    func nextFard(now: Date) -> (prayer: SalahPrayer, time: Date)? {
        if let t = dayTimes {
            for p in SalahPrayer.allCases where t.time(p) > now { return (p, t.time(p)) }
        }
        if let tm = tomorrowTimes { return (.fajr, tm.fajr) }
        return nil
    }

    /// The fard prayer whose time has begun and whose window hasn't ended.
    func currentFard(now: Date) -> SalahPrayer? {
        guard let t = dayTimes else { return nil }
        for p in SalahPrayer.allCases.reversed() where t.time(p) <= now {
            return t.windowEnd(p, nextFajr: nextFajr) > now ? p : nil
        }
        return nil
    }

    private func updateNext(now: Date) {
        if let sim = simulation { next = PrayerSlot(name: sim.prayer.rawValue, time: sim.time); return }
        next = nextFard(now: now).map { PrayerSlot(name: $0.prayer.rawValue, time: $0.time) }
    }

    private func locationChanged(lat: Double, lon: Double, city: String?) {
        guard settings.useCurrentLocation else { return }
        let moved = abs(lat - latitude) > 0.03 || abs(lon - longitude) > 0.03
        if let city { cityName = city }
        if moved { latitude = lat; longitude = lon }
        if moved || city != nil {
            settings.lastLatitude = latitude; settings.lastLongitude = longitude; settings.lastCity = cityName
            saveSettings()
        }
        if moved { warned.removeAll(); recalculate(now: Date()) }
    }

    // MARK: Engine

    func tick(force: Bool = false) {
        let now = Date()
        if dayTimes?.day != PrayerCalculator.dayKey(now) {
            let today = PrayerCalculator.dayKey(now) + "|"
            warned.removeAll(); locked = locked.filter { $0.hasPrefix(today) }; endReminded.removeAll()
            exceptions.pruneExpired(now); saveExceptions()
            recalculate(now: now)
        }
        guard let t = dayTimes else { return }

        if let lm = lockModel {
            if now >= lm.endsAt { endLock(.timeout) }
        } else if var sim = simulation {
            let lead = min(Double(max(settings.warningMinutes, 1)) * 60, sim.time.timeIntervalSince(now) > 0 ? 15 : 0)
            if !sim.warned, now >= sim.time.addingTimeInterval(-max(lead, 5)) {
                sim.warned = true
                simulation = sim
                warn(sim.prayer, at: sim.time, now: now)
            }
            if now >= sim.time {
                simulation = nil
                beginLock(Target(prayers: [sim.prayer], day: t.day, windowEnd: now.addingTimeInterval(3600),
                                 start: now, simulated: true), duration: 60)
            }
        } else {
            if !stats.expire(now: now).isEmpty { saveStats() }
            evaluate(t, now: now)
            jummah(t, now: now)
        }

        if force || now.timeIntervalSince(lastTicker) >= 30 || (next.map { $0.time <= now } ?? false) {
            lastTicker = now
            updateNext(now: now)
            updateTicker(now: now)
            updateAppearance(now: now)
        }
    }

    func windowEnd(_ p: SalahPrayer, in t: DayTimes, now: Date) -> Date {
        if exceptions.combining(now), let pair = p.combinePair { return t.windowEnd(pair.1, nextFajr: nextFajr) }
        return t.windowEnd(p, nextFajr: nextFajr)
    }

    /// Prayers a lock at `p` covers. While travelling with combining on, the pair shares one lock.
    func lockPrayers(_ p: SalahPrayer, day: String, now: Date) -> [SalahPrayer] {
        guard exceptions.combining(now), let pair = p.combinePair else { return [p] }
        return [pair.0, pair.1].filter { !stats.isDone(day, $0.rawValue) }
    }

    private func evaluate(_ t: DayTimes, now: Date) {
        guard !exceptions.locksPaused(now) else { return }
        for p in SalahPrayer.allCases {
            let key = SalahStats.key(t.day, p.rawValue)
            let start = t.time(p)
            let end = windowEnd(p, in: t, now: now)
            if stats.isDone(t.day, p.rawValue) { continue }

            let lead = TimeInterval(settings.warningMinutes * 60)
            if lead > 0, now >= start - lead, now < start, !warned.contains(key) {
                warned.insert(key)
                warn(p, at: start, now: now)
            }

            if stats.status(t.day, p.rawValue) == .pending, now >= SalahRules.endReminderTime(windowEnd: end), now < end,
               !endReminded.contains(key) {
                endReminded.insert(key)
                let mins = Int(ceil(end.timeIntervalSince(now) / 60))
                SalahNotifier.post(title: "\(p.rawValue) ends in \(mins) min", body: "There's still time to pray \(p.rawValue).")
                NurBus.shared.flash(.prayerSoon, seconds: 5)
            }

            guard settings.locksEnabled, lockModel == nil else { continue }
            let target = Target(prayers: lockPrayers(p, day: t.day, now: now), day: t.day, windowEnd: end, start: start, simulated: false)

            if let until = exceptions.snoozes[key] {
                if now >= max(until, start), now < end {
                    exceptions.snoozes[key] = nil
                    saveExceptions()
                    tryLock(target, key: key, now: now)
                }
                continue
            }
            let inLockWindow = now >= start && now < end && (now < start.addingTimeInterval(30 * 60) || deferredKey == key)
            if inLockWindow, !locked.contains(key) { tryLock(target, key: key, now: now) }
        }
    }

    private func tryLock(_ target: Target, key: String, now: Date) {
        if now.timeIntervalSince(lastDeferCheck) < 10, deferredKey == key { return }
        lastDeferCheck = now
        if PresentationDetector.shouldDefer() {
            if deferredKey != key {
                deferredKey = key
                let name = title(target.prayers)
                NurBus.shared.flash(.prayerSoon, seconds: 6)
                SalahNotifier.post(title: "Time for \(name)", body: "You look busy presenting or on a call. Nur will lock gently once you're done.")
                updateTicker(now: now)
            }
            return
        }
        deferredKey = nil
        locked.insert(key)
        beginLock(target, duration: TimeInterval(settings.lockMinutes * 60))
    }

    private func warn(_ p: SalahPrayer, at time: Date, now: Date) {
        let friday = Calendar.current.component(.weekday, from: time) == 6
        let label = (friday && p == .dhuhr) ? "Jumu'ah" : p.rawValue
        let secs = time.timeIntervalSince(now)
        let when = secs < 90 ? "in \(Int(ceil(secs))) s" : "in \(Int(ceil(secs / 60))) min"
        NurBus.shared.flash(.prayerSoon, seconds: 6)
        NurBus.shared.restingTicker = "\(label) \(SalahText.shortDuration(secs))"
        SalahNotifier.post(title: "\(label) \(when)", body: "Save your work. Nur will gently lock the screen at \(Self.clock(time)).")
        SalahNotifier.softTick()
    }

    private func jummah(_ t: DayTimes, now: Date) {
        guard Calendar.current.component(.weekday, from: now) == 6, jummahNotifiedDay != t.day,
              now >= t.sunrise, now < t.maghrib else { return }
        jummahNotifiedDay = t.day
        SalahNotifier.post(title: "Jumu'ah Mubarak 🕌",
                           body: "A gentle reminder to read Surah Al-Kahf today, make ghusl and head to the khutbah in good time.")
    }

    // MARK: Lock

    func title(_ prayers: [SalahPrayer]) -> String { prayers.map(\.rawValue).joined(separator: " & ") }

    private func beginLock(_ target: Target, duration: TimeInterval) {
        guard lockModel == nil, !target.prayers.isEmpty else { return }
        let now = Date()
        if !target.simulated {
            for p in target.prayers { stats.markPending(target.day, p.rawValue, windowEnd: target.windowEnd, now: now) }
            saveStats()
        }
        let dots: [PrayerDot] = dayTimes.map {
            SalahProgress.dots(day: $0.day, times: $0, now: now, stats: stats, current: target.prayers.first)
        } ?? Array(repeating: .upcoming, count: 5)
        let model = SalahLockModel(
            target: target,
            title: title(target.prayers),
            arabic: target.prayers.map(\.arabic).joined(separator: " و"),
            endsAt: now.addingTimeInterval(duration),
            city: cityName,
            qibla: PrayerCalculator.qiblaText(qiblaBearing),
            dots: dots,
            kidsMode: NurBus.shared.kidsMode,
            hanafi: settings.hanafiAsr,
            snoozeDefault: SalahRules.clampSnooze(now.addingTimeInterval(45 * 60), now: now, windowEnd: target.windowEnd),
            controller: self)
        lockModel = model
        NurBus.shared.mood = .prayer
        NurBus.shared.restingTicker = "\(model.title) now"
        SalahNotifier.playPrayerSound(settings.sound, directory: store.directory)
        overlay.show(model: model)
        hotKey.register { [weak self] in self?.emergencyUnlock() }
    }

    enum EndReason { case prayed, timeout, emergency, excused, exception }

    private func endLock(_ reason: EndReason) {
        guard lockModel != nil else { return }
        overlay.hide()
        hotKey.unregister()
        lockModel = nil
        switch reason {
        case .prayed: NurBus.shared.flash(.prayed, seconds: 5)
        case .excused: NurBus.shared.flash(.excused, seconds: 4)
        case .timeout, .emergency, .exception: NurBus.shared.mood = .idle
        }
        let now = Date()
        updateNext(now: now)
        updateTicker(now: now)
    }

    /// "I've prayed".
    func confirmPrayed() {
        guard let lm = lockModel else { return }
        let now = Date()
        if lm.target.simulated {
            stats.streak += 1
            stats.bestStreak = max(stats.bestStreak, stats.streak)
        } else {
            for p in lm.target.prayers { stats.markPrayed(lm.target.day, p.rawValue, windowEnd: lm.target.windowEnd, now: now) }
        }
        saveStats()
        endLock(.prayed)
    }

    func emergencyUnlock() {
        guard let lm = lockModel else { return }
        if !lm.target.simulated { stats.emergencyUnlocks += 1; saveStats() }
        endLock(.emergency)
    }

    /// Lock target, or the current prayer (for tools / no lock showing), or the next one.
    func contextTarget(now: Date) -> Target? {
        if let lm = lockModel { return lm.target }
        guard let t = dayTimes else { return nil }
        let p: SalahPrayer
        if let cur = currentFard(now: now) {
            p = cur
        } else if let nx = nextFard(now: now) {
            if nx.time > t.isha, let tm = tomorrowTimes {   // tomorrow's Fajr
                return Target(prayers: [.fajr], day: tm.day, windowEnd: tm.sunrise, start: tm.fajr, simulated: false)
            }
            p = nx.prayer
        } else {
            return nil
        }
        return Target(prayers: lockPrayers(p, day: t.day, now: now), day: t.day, windowEnd: windowEnd(p, in: t, now: now),
                      start: t.time(p), simulated: false)
    }

    /// Applies an exception. Returns (ok, message for the user).
    @discardableResult
    func applyException(_ e: SalahException, days: Int? = nil, until: Date? = nil, combine: Bool? = nil,
                        pin: String? = nil, now: Date = Date()) -> (ok: Bool, message: String) {
        let auth = ExceptionGate.authorize(kidsMode: NurBus.shared.kidsMode, pin: pin, parentPIN: parentPIN)
        guard auth == .allowed else { return (false, ExceptionGate.message(auth)) }
        let target = contextTarget(now: now)
        let simulated = target?.simulated ?? false
        switch e {
        case .excused:
            let d = max(1, min(days ?? 7, 15))
            exceptions.excusedUntil = SalahRules.endOfDays(d, from: now)
            if let target, !simulated { for p in target.prayers { stats.forget(target.day, p.rawValue) } }
            exceptions.snoozes.removeAll()
            saveExceptions(); saveStats()
            if lockModel != nil { endLock(.excused) } else { NurBus.shared.flash(.excused, seconds: 3) }
            return (true, "Excused mode is on until \(Self.dayName(exceptions.excusedUntil!)). Locks are paused and nothing is recorded.")
        case .unwell:
            exceptions.unwellUntil = SalahRules.endOfDays(1, from: now)
            if let target, !simulated {
                for p in target.prayers { stats.markUnwell(target.day, p.rawValue, windowEnd: target.windowEnd, now: now) }
            }
            saveExceptions(); saveStats()
            if lockModel != nil { endLock(.exception) }
            NurBus.shared.flash(.excused, seconds: 3)
            return (true, "Get well soon. Locks are paused for today. If you can, pray as you're able, sitting or lying down is fine.")
        case .travelling:
            let d = max(1, min(days ?? 3, 30))
            exceptions.travelUntil = SalahRules.endOfDays(d, from: now)
            exceptions.combineWhileTravelling = combine ?? !settings.hanafiAsr
            if let target, !simulated, let t = dayTimes, let first = target.prayers.first {
                let end = windowEnd(first, in: t, now: now)
                for p in lockPrayers(first, day: target.day, now: now) {
                    let k = SalahStats.key(target.day, p.rawValue)
                    if stats.records[k]?.status == .pending { stats.records[k]?.windowEnd = end }
                }
            }
            saveExceptions(); saveStats()
            if lockModel != nil { endLock(.exception) }
            let combineText = exceptions.combineWhileTravelling
                ? " Dhuhr+Asr and Maghrib+Isha will share one lock." : ""
            return (true, "Safe travels until \(Self.dayName(exceptions.travelUntil!)).\(combineText) \(SalahRules.travelInfo)")
        case .busy:
            guard let target, let first = target.prayers.first else { return (false, "There's no prayer to snooze right now.") }
            let wanted = until ?? now.addingTimeInterval(45 * 60)
            let at = SalahRules.clampSnooze(wanted, now: now, windowEnd: target.windowEnd)
            if !simulated {
                exceptions.snoozes[SalahStats.key(target.day, first.rawValue)] = at
                saveExceptions()
            } else {
                simulation = Simulation(prayer: first, time: at, warned: true)
            }
            if lockModel != nil { endLock(.exception) }
            let endName = SalahPrayer.allCases.firstIndex(of: first).map { i -> String in
                first == .fajr ? "sunrise" : (i + 1 < SalahPrayer.allCases.count ? SalahPrayer.allCases[i + 1].rawValue : "Fajr")
            } ?? "the window"
            return (true, "Good luck. Nur will remind you at \(Self.clock(at)), and again before \(first.rawValue) ends (at \(endName), \(Self.clock(target.windowEnd))).")
        }
    }

    func endExcused() { exceptions.excusedUntil = nil; saveExceptions() }
    func endTravel() { exceptions.travelUntil = nil; saveExceptions() }
    func endUnwell() { exceptions.unwellUntil = nil; saveExceptions() }

    /// Mark a prayer prayed without a lock (e.g. "I prayed Asr at the masjid").
    @discardableResult
    func markPrayed(_ p: SalahPrayer, now: Date = Date()) -> Bool {
        guard let t = dayTimes, t.time(p) <= now else { return false }
        let ok = stats.markPrayed(t.day, p.rawValue, windowEnd: windowEnd(p, in: t, now: now), now: now)
        saveStats()
        if ok { NurBus.shared.flash(.prayed, seconds: 4) }
        if lockModel?.target.prayers.contains(p) == true { endLock(.prayed) }
        return ok
    }

    func makeUpQada(_ id: String) { stats.makeUp(id, now: Date()); saveStats() }
    func didPrayQada(_ id: String) { stats.didPray(id, now: Date()); saveStats() }

    // MARK: Ticker + seasons

    func updateTicker(now: Date) {
        guard let t = dayTimes else { return }
        var text: String
        if let lm = lockModel {
            text = "\(lm.title) now"
        } else if let dk = deferredKey, let name = dk.split(separator: "|").last {
            text = "\(name) · after your call"
        } else if let sim = simulation {
            text = "\(sim.prayer.rawValue) \(SalahText.shortDuration(sim.time.timeIntervalSince(now)))"
        } else {
            let cur = currentFard(now: now)
            text = SalahText.ticker(now: now,
                                    current: cur.map { ($0.rawValue, t.time($0)) },
                                    currentDone: cur.map { stats.isDone(t.day, $0.rawValue) || exceptions.locksPaused(now) } ?? true,
                                    next: nextFard(now: now).map { ($0.prayer.rawValue, $0.time) })
        }
        if isRamadan, lockModel == nil {
            if now >= t.fajr && now < t.maghrib {
                let iftar = "Iftar \(SalahText.shortDuration(t.maghrib.timeIntervalSince(now)))"
                text = nextFard(now: now)?.prayer == .maghrib ? iftar : "\(text) · \(iftar)"
            } else {
                let suhoorEnd = now < t.fajr ? t.fajr : nextFajr
                text += " · Suhoor \(SalahText.shortDuration(suhoorEnd.timeIntervalSince(now)))"
            }
        }
        if NurBus.shared.restingTicker != text { NurBus.shared.restingTicker = text }
    }

    func updateAppearance(now: Date) {
        guard let t = dayTimes else { return }
        var a = NurBus.shared.appearance
        let friday = Calendar.current.component(.weekday, from: now) == 6
        a.outfit = isRamadan ? .lantern : (friday ? .kufi : .none)
        a.night = now >= t.isha || now < t.fajr
        if a != NurBus.shared.appearance { NurBus.shared.appearance = a }
    }

    // MARK: Settings

    func updateSettings(_ change: (inout SalahSettings) -> Void) {
        let old = settings
        change(&settings)
        guard settings != old else { return }
        if settings.useCurrentLocation != old.useCurrentLocation || settings.manualLatitude != old.manualLatitude
            || settings.manualLongitude != old.manualLongitude {
            if settings.useCurrentLocation {
                if started { location.start() }
                if let lat = settings.lastLatitude, let lon = settings.lastLongitude {
                    latitude = lat; longitude = lon; cityName = settings.lastCity ?? "your location"
                }
            } else {
                location.stop()
                if let lat = settings.manualLatitude, let lon = settings.manualLongitude {
                    latitude = lat; longitude = lon; cityName = settings.manualCityName ?? "your location"
                }
            }
        }
        saveSettings()
        warned.removeAll()
        recalculate(now: Date())
        updateTicker(now: Date())
    }

    func setManualLocation(lat: Double, lon: Double, name: String?) {
        updateSettings {
            $0.useCurrentLocation = false
            $0.manualLatitude = lat; $0.manualLongitude = lon
            $0.manualCityName = name
        }
        cityName = name ?? String(format: "%.3f, %.3f", lat, lon)
    }

    // MARK: Persistence

    private func saveSettings() { store.save(settings, SalahStore.settingsFile) }
    private func saveStats() { store.save(stats, SalahStore.statsFile) }
    private func saveExceptions() { store.save(exceptions, SalahStore.privateFile) }

    // MARK: Formatting

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "jj:mm", options: 0, locale: .current) ?? "HH:mm"
        return f.string(from: d)
    }

    static func dayName(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d.addingTimeInterval(-60))   // end-of-day midnight reads as the day before
    }
}
