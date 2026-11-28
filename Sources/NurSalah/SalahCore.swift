// Pure, testable salah logic: prayer times, qibla, hijri date, countdowns, ticker text,
// exception rules and stats. No AppKit here so the unit tests can drive all of it.
import Foundation
import CryptoKit
import Adhan
import NurCore

// MARK: - Prayers

enum SalahPrayer: String, CaseIterable, Codable, Sendable {
    case fajr = "Fajr", dhuhr = "Dhuhr", asr = "Asr", maghrib = "Maghrib", isha = "Isha"

    var arabic: String {
        switch self {
        case .fajr: return "الفجر"
        case .dhuhr: return "الظهر"
        case .asr: return "العصر"
        case .maghrib: return "المغرب"
        case .isha: return "العشاء"
        }
    }

    init?(name: String) {
        let n = name.lowercased()
        switch n {
        case "fajr", "subh", "fajar": self = .fajr
        case "dhuhr", "zuhr", "zohr", "duhr", "jumuah", "jummah", "jumu'ah": self = .dhuhr
        case "asr": self = .asr
        case "maghrib": self = .maghrib
        case "isha", "ishaa", "esha": self = .isha
        default: return nil
        }
    }

    /// Which prayer a traveller may join this one with (jam'), as (first, second).
    var combinePair: (SalahPrayer, SalahPrayer)? {
        switch self {
        case .dhuhr, .asr: return (.dhuhr, .asr)
        case .maghrib, .isha: return (.maghrib, .isha)
        case .fajr: return nil
        }
    }
}

enum SalahSoundMode: String, Codable, CaseIterable, Sendable {
    case adhan, chime, silent
    var label: String { switch self { case .adhan: return "Adhan"; case .chime: return "Soft chime"; case .silent: return "Silent" } }
}

// MARK: - Settings (persisted as JSON)

struct SalahSettings: Codable, Equatable, Sendable {
    var method: String = CalculationMethod.moonsightingCommittee.rawValue
    var hanafiAsr: Bool = false
    var useCurrentLocation: Bool = true
    var manualCityName: String? = nil
    var manualLatitude: Double? = nil
    var manualLongitude: Double? = nil
    var lockMinutes: Int = 10
    var sound: SalahSoundMode = .chime
    var warningMinutes: Int = 10
    var locksEnabled: Bool = true
    var lastCity: String? = nil
    var lastLatitude: Double? = nil
    var lastLongitude: Double? = nil

    init() {}

    // Tolerant decoding: keys added in later versions fall back to their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SalahSettings()
        method = try c.decodeIfPresent(String.self, forKey: .method) ?? d.method
        hanafiAsr = try c.decodeIfPresent(Bool.self, forKey: .hanafiAsr) ?? d.hanafiAsr
        useCurrentLocation = try c.decodeIfPresent(Bool.self, forKey: .useCurrentLocation) ?? d.useCurrentLocation
        manualCityName = try c.decodeIfPresent(String.self, forKey: .manualCityName)
        manualLatitude = try c.decodeIfPresent(Double.self, forKey: .manualLatitude)
        manualLongitude = try c.decodeIfPresent(Double.self, forKey: .manualLongitude)
        lockMinutes = try c.decodeIfPresent(Int.self, forKey: .lockMinutes) ?? d.lockMinutes
        sound = try c.decodeIfPresent(SalahSoundMode.self, forKey: .sound) ?? d.sound
        warningMinutes = try c.decodeIfPresent(Int.self, forKey: .warningMinutes) ?? d.warningMinutes
        locksEnabled = try c.decodeIfPresent(Bool.self, forKey: .locksEnabled) ?? d.locksEnabled
        lastCity = try c.decodeIfPresent(String.self, forKey: .lastCity)
        lastLatitude = try c.decodeIfPresent(Double.self, forKey: .lastLatitude)
        lastLongitude = try c.decodeIfPresent(Double.self, forKey: .lastLongitude)
    }

    static let lockChoices = [5, 10, 15, 20]

    var calculationMethod: CalculationMethod { CalculationMethod(rawValue: method) ?? .moonsightingCommittee }

    static func methodName(_ m: CalculationMethod) -> String {
        switch m {
        case .muslimWorldLeague: return "Muslim World League"
        case .egyptian: return "Egyptian General Authority"
        case .karachi: return "Karachi (Univ. of Islamic Sciences)"
        case .ummAlQura: return "Umm al-Qura, Makkah"
        case .dubai: return "Dubai"
        case .moonsightingCommittee: return "Moonsighting Committee (UK default)"
        case .northAmerica: return "ISNA (North America)"
        case .kuwait: return "Kuwait"
        case .qatar: return "Qatar"
        case .singapore: return "Singapore"
        case .tehran: return "Tehran"
        case .turkey: return "Diyanet (Turkey)"
        case .other: return "Other"
        }
    }
}

// MARK: - Day times

struct DayTimes: Equatable, Sendable {
    let day: String          // "2026-11-28" in local time
    let fajr: Date, sunrise: Date, dhuhr: Date, asr: Date, maghrib: Date, isha: Date

    func time(_ p: SalahPrayer) -> Date {
        switch p {
        case .fajr: return fajr
        case .dhuhr: return dhuhr
        case .asr: return asr
        case .maghrib: return maghrib
        case .isha: return isha
        }
    }

    var slots: [PrayerSlot] {
        [PrayerSlot(name: "Fajr", time: fajr), PrayerSlot(name: "Sunrise", time: sunrise),
         PrayerSlot(name: "Dhuhr", time: dhuhr), PrayerSlot(name: "Asr", time: asr),
         PrayerSlot(name: "Maghrib", time: maghrib), PrayerSlot(name: "Isha", time: isha)]
    }

    /// When the time for a prayer ends (start of the next one; Fajr ends at sunrise,
    /// Isha at the next Fajr).
    func windowEnd(_ p: SalahPrayer, nextFajr: Date) -> Date {
        switch p {
        case .fajr: return sunrise
        case .dhuhr: return asr
        case .asr: return maghrib
        case .maghrib: return isha
        case .isha: return nextFajr
        }
    }
}

enum PrayerCalculator {
    static let londonLatitude = 51.5074
    static let londonLongitude = -0.1278

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func parameters(_ settings: SalahSettings, latitude: Double, longitude: Double) -> CalculationParameters {
        var params = settings.calculationMethod.params
        params.madhab = settings.hanafiAsr ? .hanafi : .shafi
        params.highLatitudeRule = HighLatitudeRule.recommended(for: Coordinates(latitude: latitude, longitude: longitude))
        return params
    }

    static func times(for date: Date, latitude: Double, longitude: Double,
                      settings: SalahSettings, calendar: Calendar = .current) -> DayTimes? {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let pt = PrayerTimes(coordinates: Coordinates(latitude: latitude, longitude: longitude),
                                   date: comps,
                                   calculationParameters: parameters(settings, latitude: latitude, longitude: longitude))
        else { return nil }
        return DayTimes(day: dayKey(date, calendar: calendar), fajr: pt.fajr, sunrise: pt.sunrise,
                        dhuhr: pt.dhuhr, asr: pt.asr, maghrib: pt.maghrib, isha: pt.isha)
    }

    static func qibla(latitude: Double, longitude: Double) -> Double {
        Qibla(coordinates: Coordinates(latitude: latitude, longitude: longitude)).direction
    }

    static func compassName(_ degrees: Double) -> String {
        let names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((d + 22.5) / 45) % 8]
    }

    static func qiblaText(_ degrees: Double) -> String {
        "Qibla \(Int(degrees.rounded()))° \(compassName(degrees))"
    }

    static let hijriMonths = ["Muharram", "Safar", "Rabi al-Awwal", "Rabi al-Thani", "Jumada al-Ula",
                              "Jumada al-Akhirah", "Rajab", "Sha'ban", "Ramadan", "Shawwal",
                              "Dhu al-Qadah", "Dhu al-Hijjah"]

    struct Hijri: Equatable { let day: Int; let month: Int; let year: Int
        var text: String { "\(day) \(PrayerCalculator.hijriMonths[max(0, min(11, month - 1))]) \(year)" }
        var isRamadan: Bool { month == 9 }
    }

    static func hijri(_ date: Date, timeZone: TimeZone = .current) -> Hijri {
        var cal = Calendar(identifier: .islamicUmmAlQura)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return Hijri(day: c.day ?? 1, month: c.month ?? 1, year: c.year ?? 1448)
    }
}

// MARK: - Countdown + ticker text

enum SalahText {
    /// "8:42" (or "1:05:09" over an hour). Never negative.
    static func countdown(from now: Date, to end: Date) -> String {
        let total = max(0, Int(ceil(end.timeIntervalSince(now))))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "42m", "1h 5m", "3h". Rounds up so "0m" never shows before the time.
    static func shortDuration(_ seconds: TimeInterval) -> String {
        let mins = max(0, Int(ceil(seconds / 60)))
        if mins < 60 { return "\(mins)m" }
        let h = mins / 60, m = mins % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// Resting-island ticker. `current` = the prayer whose time most recently began.
    static func ticker(now: Date, current: (name: String, start: Date)?, currentDone: Bool,
                       next: (name: String, time: Date)?, nowWindow: TimeInterval = 20 * 60) -> String {
        if let current, !currentDone, now >= current.start, now.timeIntervalSince(current.start) < nowWindow {
            return "\(current.name) now"
        }
        guard let next else { return "" }
        return "\(next.name) \(shortDuration(next.time.timeIntervalSince(now)))"
    }
}

// MARK: - Exceptions

enum SalahException: String, Codable, CaseIterable, Sendable {
    case excused, unwell, travelling, busy
    var label: String {
        switch self {
        case .excused: return "Excused (private)"
        case .unwell: return "Unwell"
        case .travelling: return "Travelling"
        case .busy: return "In an exam or meeting"
        }
    }
}

/// Private exception state. Persisted on its own file, never inside the stats.
struct SalahExceptionState: Codable, Equatable, Sendable {
    var excusedUntil: Date? = nil
    var unwellUntil: Date? = nil
    var travelUntil: Date? = nil
    var combineWhileTravelling: Bool = true
    var snoozes: [String: Date] = [:]   // slot key → relock time

    func isExcused(_ now: Date) -> Bool { (excusedUntil ?? .distantPast) > now }
    func isUnwell(_ now: Date) -> Bool { (unwellUntil ?? .distantPast) > now }
    func isTravelling(_ now: Date) -> Bool { (travelUntil ?? .distantPast) > now }
    func combining(_ now: Date) -> Bool { isTravelling(now) && combineWhileTravelling }

    /// Locks are paused entirely (excused or unwell).
    func locksPaused(_ now: Date) -> Bool { isExcused(now) || isUnwell(now) }

    mutating func pruneExpired(_ now: Date) {
        if let e = excusedUntil, e <= now { excusedUntil = nil }
        if let u = unwellUntil, u <= now { unwellUntil = nil }
        if let t = travelUntil, t <= now { travelUntil = nil }
        snoozes = snoozes.filter { $0.value > now.addingTimeInterval(-86_400) }
    }
}

enum SalahRules {
    /// End of the `days`-th day from now (local midnight), so "3 days" means through the end of day 3.
    static func endOfDays(_ days: Int, from now: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: max(1, days), to: start) ?? now.addingTimeInterval(Double(days) * 86_400)
    }

    /// The snooze ("exam or meeting") relock time, kept inside the prayer window:
    /// at least 1 minute from now and at most 10 minutes before the window ends.
    static func clampSnooze(_ wanted: Date, now: Date, windowEnd: Date) -> Date {
        let latest = windowEnd.addingTimeInterval(-10 * 60)
        let earliest = now.addingTimeInterval(60)
        if latest <= earliest { return earliest }
        return min(max(wanted, earliest), latest)
    }

    /// When to remind before the window ends.
    static func endReminderTime(windowEnd: Date) -> Date { windowEnd.addingTimeInterval(-15 * 60) }

    static let travelInfo = """
    Travelling (safar): you may shorten the four-rak'ah prayers, Dhuhr, Asr and Isha, to two (qasr). \
    Fajr and Maghrib stay as they are. Many scholars also allow joining Dhuhr with Asr and Maghrib with Isha (jam'), \
    either early or late. The distance and how many days count as travel differ between the schools \
    (often around 48 miles / 80 km, and a stay of up to 4 days), so follow your madhab.
    """
    static let hanafiTravelNote = "In the Hanafi school, joining prayers is only done at Arafah and Muzdalifah; qasr still applies."
}

// MARK: - Parent PIN

protocol PINStorage: AnyObject {
    func load() -> Data?
    func save(_ data: Data?)
}

final class InMemoryPINStorage: PINStorage {
    var data: Data?
    init() {}
    func load() -> Data? { data }
    func save(_ data: Data?) { self.data = data }
}

/// Generic-password item in the login Keychain. Stores salt (16 bytes) + SHA-256(salt || pin).
final class KeychainPINStorage: PINStorage {
    let service = "app.nur.salah.parent-pin"
    let account = "parent"
    init() {}

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func load() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    func save(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        guard let data else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(q as CFDictionary, nil)
    }
}

enum PINError: Error, Equatable { case badFormat, mismatch, wrongCurrentPIN }

final class ParentPIN {
    let storage: PINStorage
    init(storage: PINStorage) { self.storage = storage }

    static func isValidFormat(_ pin: String) -> Bool {
        (4...8).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static func hash(_ pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }

    var isSet: Bool { (storage.load()?.count ?? 0) == 48 }

    /// Sets (or replaces) the PIN. Replacing needs the current PIN.
    func set(_ pin: String, confirm: String, current: String? = nil) throws {
        guard Self.isValidFormat(pin) else { throw PINError.badFormat }
        guard pin == confirm else { throw PINError.mismatch }
        if isSet, !verify(current ?? "") { throw PINError.wrongCurrentPIN }
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        if ok != errSecSuccess { salt = Data(UUID().uuidString.utf8.prefix(16)) }
        storage.save(salt + Self.hash(pin, salt: salt))
    }

    func verify(_ pin: String) -> Bool {
        guard let blob = storage.load(), blob.count == 48 else { return false }
        let salt = blob.prefix(16), stored = blob.suffix(32)
        let candidate = Self.hash(pin, salt: Data(salt))
        // constant-time compare
        var diff: UInt8 = 0
        for (a, b) in zip(candidate, stored) { diff |= a ^ b }
        return diff == 0 && candidate.count == stored.count
    }

    func clear(current: String) throws {
        guard verify(current) else { throw PINError.wrongCurrentPIN }
        storage.save(nil)
    }
}

enum ExceptionAuth: Equatable { case allowed, needsPIN, wrongPIN, noPINSet }

enum ExceptionGate {
    /// Outside Kids mode exceptions are always allowed. In Kids mode they need the parent PIN.
    static func authorize(kidsMode: Bool, pin: String?, parentPIN: ParentPIN) -> ExceptionAuth {
        guard kidsMode else { return .allowed }
        guard parentPIN.isSet else { return .noPINSet }
        guard let pin, !pin.isEmpty else { return .needsPIN }
        return parentPIN.verify(pin) ? .allowed : .wrongPIN
    }

    static func message(_ auth: ExceptionAuth) -> String {
        switch auth {
        case .allowed: return ""
        case .needsPIN: return "In Kids mode, a parent needs to enter their PIN."
        case .wrongPIN: return "That PIN isn't right. Try again."
        case .noPINSet: return "Kids mode is on but no parent PIN is set yet. A parent can set one in Settings."
        }
    }
}

// MARK: - Stats

enum PrayerStatus: String, Codable, Sendable {
    case pending      // lock happened, not confirmed yet
    case onTime       // prayed inside its window
    case late         // marked prayed after the window
    case missed       // window ended unconfirmed → qada list
    case madeUp       // a missed prayer that was made up (qada done)
    case unwell
    var counted: Bool { self == .onTime || self == .late || self == .madeUp }
}

struct PrayerRecord: Codable, Equatable, Sendable, Identifiable {
    var day: String
    var prayer: String
    var status: PrayerStatus
    var windowEnd: Date
    var updated: Date
    var id: String { "\(day)|\(prayer)" }
}

struct SalahStats: Codable, Equatable, Sendable {
    var records: [String: PrayerRecord] = [:]
    var streak: Int = 0
    var bestStreak: Int = 0
    var emergencyUnlocks: Int = 0

    static func key(_ day: String, _ prayer: String) -> String { "\(day)|\(prayer)" }

    func status(_ day: String, _ prayer: String) -> PrayerStatus? { records[Self.key(day, prayer)]?.status }

    func isDone(_ day: String, _ prayer: String) -> Bool {
        guard let s = status(day, prayer) else { return false }
        return s.counted || s == .unwell
    }

    mutating func markPending(_ day: String, _ prayer: String, windowEnd: Date, now: Date) {
        let k = Self.key(day, prayer)
        if records[k] == nil {
            records[k] = PrayerRecord(day: day, prayer: prayer, status: .pending, windowEnd: windowEnd, updated: now)
        }
    }

    /// "I've prayed". Returns true if this changed anything (streak +1).
    @discardableResult
    mutating func markPrayed(_ day: String, _ prayer: String, windowEnd: Date, now: Date) -> Bool {
        let k = Self.key(day, prayer)
        if let r = records[k], r.status.counted { return false }
        let wasMissed = records[k]?.status == .missed
        let status: PrayerStatus = wasMissed ? .madeUp : (now <= windowEnd ? .onTime : .late)
        records[k] = PrayerRecord(day: day, prayer: prayer, status: status, windowEnd: windowEnd, updated: now)
        if status == .onTime {
            streak += 1
            bestStreak = max(bestStreak, streak)
        }
        return true
    }

    mutating func markUnwell(_ day: String, _ prayer: String, windowEnd: Date, now: Date) {
        let k = Self.key(day, prayer)
        if let r = records[k], r.status.counted { return }
        records[k] = PrayerRecord(day: day, prayer: prayer, status: .unwell, windowEnd: windowEnd, updated: now)
    }

    /// Excused mode: wipe any trace of this prayer.
    mutating func forget(_ day: String, _ prayer: String) {
        records[Self.key(day, prayer)] = nil
    }

    /// Pending records whose window has ended become missed (qada). Missing one resets the streak.
    @discardableResult
    mutating func expire(now: Date) -> [PrayerRecord] {
        var newlyMissed: [PrayerRecord] = []
        for (k, r) in records where r.status == .pending && r.windowEnd <= now {
            records[k]?.status = .missed
            records[k]?.updated = now
            newlyMissed.append(records[k]!)
        }
        if !newlyMissed.isEmpty { streak = 0 }
        return newlyMissed
    }

    mutating func makeUp(_ id: String, now: Date) {
        guard records[id]?.status == .missed else { return }
        records[id]?.status = .madeUp
        records[id]?.updated = now
    }

    /// "Actually I did pray it on time": removes it from qada without touching the streak.
    mutating func didPray(_ id: String, now: Date) {
        guard records[id]?.status == .missed else { return }
        records[id]?.status = .onTime
        records[id]?.updated = now
    }

    var qada: [PrayerRecord] {
        records.values.filter { $0.status == .missed }.sorted { ($0.day, order($0.prayer)) < ($1.day, order($1.prayer)) }
    }

    private func order(_ p: String) -> Int { SalahPrayer.allCases.firstIndex { $0.rawValue == p } ?? 9 }

    /// (prayed on time, prayed at all, recorded) over the given days.
    func summary(days: [String]) -> (onTime: Int, prayed: Int, total: Int) {
        let set = Set(days)
        let rs = records.values.filter { set.contains($0.day) }
        return (rs.filter { $0.status == .onTime }.count,
                rs.filter { $0.status.counted }.count,
                days.count * 5)
    }
}

// MARK: - Progress dots

enum PrayerDot: Equatable, Sendable { case prayed, current, missed, upcoming, past }

enum SalahProgress {
    static func dots(day: String, times: DayTimes, now: Date, stats: SalahStats, current: SalahPrayer?) -> [PrayerDot] {
        SalahPrayer.allCases.map { p in
            if let s = stats.status(day, p.rawValue) {
                if s.counted { return .prayed }
                if s == .missed { return .missed }
            }
            if p == current { return .current }
            return times.time(p) > now ? .upcoming : .past
        }
    }
}
