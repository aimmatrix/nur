import XCTest
import NurCore
@testable import NurSalah

final class SalahTimesTests: XCTestCase {
    var london: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        london.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// Minutes after local midnight, for range checks.
    func minutes(_ d: Date) -> Int {
        let c = london.dateComponents([.hour, .minute], from: d)
        return c.hour! * 60 + c.minute!
    }

    func londonTimes(_ day: Date, hanafi: Bool = false) -> DayTimes {
        var s = SalahSettings()
        s.hanafiAsr = hanafi
        return PrayerCalculator.times(for: day, latitude: 51.5074, longitude: -0.1278, settings: s, calendar: london)!
    }

    func testDefaultsAreUK() {
        let s = SalahSettings()
        XCTAssertEqual(s.calculationMethod, .moonsightingCommittee)
        XCTAssertFalse(s.hanafiAsr)
        XCTAssertEqual(s.lockMinutes, 10)
        XCTAssertEqual(s.warningMinutes, 10)
    }

    func testLondonEquinoxTimesAreSane() {
        let t = londonTimes(date(2026, 3, 20))
        XCTAssertEqual(t.day, "2026-03-20")
        // 20 March 2026, London (GMT). Sunrise ≈ 06:03, Dhuhr ≈ 12:07, Maghrib ≈ 18:13.
        XCTAssertTrue((4 * 60 + 30...5 * 60 + 30).contains(minutes(t.fajr)), "Fajr \(minutes(t.fajr))")
        XCTAssertTrue((5 * 60 + 50...6 * 60 + 15).contains(minutes(t.sunrise)), "Sunrise \(minutes(t.sunrise))")
        XCTAssertTrue((12 * 60...12 * 60 + 20).contains(minutes(t.dhuhr)), "Dhuhr \(minutes(t.dhuhr))")
        XCTAssertTrue((15 * 60...16 * 60).contains(minutes(t.asr)), "Asr \(minutes(t.asr))")
        XCTAssertTrue((18 * 60 + 5...18 * 60 + 25).contains(minutes(t.maghrib)), "Maghrib \(minutes(t.maghrib))")
        XCTAssertTrue((19 * 60 + 15...20 * 60 + 15).contains(minutes(t.isha)), "Isha \(minutes(t.isha))")
    }

    func testLondonWinterTimesAreSane() {
        let t = londonTimes(date(2026, 12, 21))
        XCTAssertTrue((7 * 60 + 55...8 * 60 + 10).contains(minutes(t.sunrise)), "Sunrise \(minutes(t.sunrise))")
        XCTAssertTrue((11 * 60 + 50...12 * 60 + 5).contains(minutes(t.dhuhr)), "Dhuhr \(minutes(t.dhuhr))")
        XCTAssertTrue((15 * 60 + 45...16 * 60 + 5).contains(minutes(t.maghrib)), "Maghrib \(minutes(t.maghrib))")
    }

    func testOrderIsCorrectAllYear() {
        var day = date(2026, 1, 1)
        for _ in 0..<365 {
            let t = londonTimes(day)
            XCTAssertLessThan(t.fajr, t.sunrise, t.day)
            XCTAssertLessThan(t.sunrise, t.dhuhr, t.day)
            XCTAssertLessThan(t.dhuhr, t.asr, t.day)
            XCTAssertLessThan(t.asr, t.maghrib, t.day)
            XCTAssertLessThan(t.maghrib, t.isha, t.day)
            XCTAssertEqual(t.slots.map(\.name), ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"])
            day = london.date(byAdding: .day, value: 1, to: day)!
        }
    }

    func testHanafiAsrIsLater() {
        let shafi = londonTimes(date(2026, 6, 1)), hanafi = londonTimes(date(2026, 6, 1), hanafi: true)
        XCTAssertGreaterThan(hanafi.asr.timeIntervalSince(shafi.asr), 30 * 60)
        XCTAssertEqual(hanafi.dhuhr, shafi.dhuhr)
    }

    func testWindowEnds() {
        let t = londonTimes(date(2026, 3, 20)), tomorrow = londonTimes(date(2026, 3, 21))
        XCTAssertEqual(t.windowEnd(.fajr, nextFajr: tomorrow.fajr), t.sunrise)
        XCTAssertEqual(t.windowEnd(.dhuhr, nextFajr: tomorrow.fajr), t.asr)
        XCTAssertEqual(t.windowEnd(.isha, nextFajr: tomorrow.fajr), tomorrow.fajr)
    }

    func testQiblaFromLondon() {
        let q = PrayerCalculator.qibla(latitude: 51.5074, longitude: -0.1278)
        XCTAssertEqual(q, 119, accuracy: 1.0)
        XCTAssertEqual(PrayerCalculator.compassName(q), "south-east")
        XCTAssertEqual(PrayerCalculator.qiblaText(q), "Qibla 119° south-east")
        XCTAssertEqual(PrayerCalculator.compassName(0), "north")
        XCTAssertEqual(PrayerCalculator.compassName(359), "north")
        XCTAssertEqual(PrayerCalculator.compassName(270), "west")
    }

    func testHijriDate() {
        // 1 Ramadan 1447 ≈ 18/19 Feb 2026 (Umm al-Qura).
        let h = PrayerCalculator.hijri(date(2026, 3, 1), timeZone: london.timeZone)
        XCTAssertEqual(h.year, 1447)
        XCTAssertEqual(h.month, 9)
        XCTAssertTrue(h.isRamadan)
        XCTAssertTrue(h.text.hasSuffix("Ramadan 1447"), h.text)
        XCTAssertEqual(PrayerCalculator.hijriMonths.count, 12)
    }
}

final class SalahCountdownTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testCountdown() {
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(522)), "8:42")
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(600)), "10:00")
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(59.2)), "1:00")   // rounds up
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(3)), "0:03")
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(3_909)), "1:05:09")
        XCTAssertEqual(SalahText.countdown(from: t0, to: t0.addingTimeInterval(-30)), "0:00")   // never negative
    }

    func testShortDuration() {
        XCTAssertEqual(SalahText.shortDuration(42 * 60), "42m")
        XCTAssertEqual(SalahText.shortDuration(41 * 60 + 5), "42m")
        XCTAssertEqual(SalahText.shortDuration(65 * 60), "1h 5m")
        XCTAssertEqual(SalahText.shortDuration(120 * 60), "2h")
        XCTAssertEqual(SalahText.shortDuration(-5), "0m")
    }

    func testTicker() {
        let asr = t0.addingTimeInterval(42 * 60)
        XCTAssertEqual(SalahText.ticker(now: t0, current: nil, currentDone: true, next: ("Asr", asr)), "Asr 42m")
        // Just started and not prayed yet → "Asr now"
        XCTAssertEqual(SalahText.ticker(now: t0, current: ("Asr", t0.addingTimeInterval(-60)), currentDone: false,
                                        next: ("Maghrib", t0.addingTimeInterval(7200))), "Asr now")
        // Prayed → countdown to the next one
        XCTAssertEqual(SalahText.ticker(now: t0, current: ("Asr", t0.addingTimeInterval(-60)), currentDone: true,
                                        next: ("Maghrib", t0.addingTimeInterval(7200))), "Maghrib 2h")
        // Long after the start → next countdown again
        XCTAssertEqual(SalahText.ticker(now: t0, current: ("Asr", t0.addingTimeInterval(-3600)), currentDone: false,
                                        next: ("Maghrib", t0.addingTimeInterval(1800))), "Maghrib 30m")
    }

    func testSnoozeClamp() {
        let end = t0.addingTimeInterval(3 * 3600)
        // inside the window: kept
        XCTAssertEqual(SalahRules.clampSnooze(t0.addingTimeInterval(3600), now: t0, windowEnd: end), t0.addingTimeInterval(3600))
        // too late: pulled back to 10 min before the window ends
        XCTAssertEqual(SalahRules.clampSnooze(end, now: t0, windowEnd: end), end.addingTimeInterval(-600))
        // in the past: at least a minute from now
        XCTAssertEqual(SalahRules.clampSnooze(t0.addingTimeInterval(-60), now: t0, windowEnd: end), t0.addingTimeInterval(60))
        XCTAssertEqual(SalahRules.endReminderTime(windowEnd: end), end.addingTimeInterval(-900))
    }

    func testEndOfDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 15, minute: 56))!
        let end = SalahRules.endOfDays(3, from: now, calendar: cal)
        XCTAssertEqual(end, cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0)))
    }
}

final class SalahPINTests: XCTestCase {
    func testFormat() {
        XCTAssertTrue(ParentPIN.isValidFormat("1234"))
        XCTAssertTrue(ParentPIN.isValidFormat("12345678"))
        XCTAssertFalse(ParentPIN.isValidFormat("123"))
        XCTAssertFalse(ParentPIN.isValidFormat("123456789"))
        XCTAssertFalse(ParentPIN.isValidFormat("12a4"))
        XCTAssertFalse(ParentPIN.isValidFormat("١٢٣٤"))   // non-ASCII digits rejected
    }

    func testSetVerifyChangeClear() throws {
        let storage = InMemoryPINStorage()
        let pin = ParentPIN(storage: storage)
        XCTAssertFalse(pin.isSet)
        XCTAssertThrowsError(try pin.set("12", confirm: "12")) { XCTAssertEqual($0 as? PINError, .badFormat) }
        XCTAssertThrowsError(try pin.set("1234", confirm: "1235")) { XCTAssertEqual($0 as? PINError, .mismatch) }
        try pin.set("1234", confirm: "1234")
        XCTAssertTrue(pin.isSet)
        XCTAssertTrue(pin.verify("1234"))
        XCTAssertFalse(pin.verify("4321"))
        XCTAssertFalse(pin.verify(""))
        // stored hashed + salted, never the PIN itself
        let blob = try XCTUnwrap(storage.data)
        XCTAssertEqual(blob.count, 48)
        XCTAssertNil(blob.range(of: Data("1234".utf8)))
        // changing needs the current PIN
        XCTAssertThrowsError(try pin.set("5678", confirm: "5678", current: "0000")) { XCTAssertEqual($0 as? PINError, .wrongCurrentPIN) }
        try pin.set("5678", confirm: "5678", current: "1234")
        XCTAssertTrue(pin.verify("5678"))
        XCTAssertFalse(pin.verify("1234"))
        XCTAssertThrowsError(try pin.clear(current: "1234"))
        try pin.clear(current: "5678")
        XCTAssertFalse(pin.isSet)
    }

    func testSaltMakesHashesDiffer() throws {
        let a = InMemoryPINStorage(), b = InMemoryPINStorage()
        try ParentPIN(storage: a).set("1234", confirm: "1234")
        try ParentPIN(storage: b).set("1234", confirm: "1234")
        XCTAssertNotEqual(a.data, b.data)
    }

    func testExceptionGate() throws {
        let pin = ParentPIN(storage: InMemoryPINStorage())
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: false, pin: nil, parentPIN: pin), .allowed)
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: true, pin: "1234", parentPIN: pin), .noPINSet)
        try pin.set("2468", confirm: "2468")
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: false, pin: nil, parentPIN: pin), .allowed)
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: true, pin: nil, parentPIN: pin), .needsPIN)
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: true, pin: "1111", parentPIN: pin), .wrongPIN)
        XCTAssertEqual(ExceptionGate.authorize(kidsMode: true, pin: "2468", parentPIN: pin), .allowed)
    }
}

final class SalahStatsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testPrayedOnTimeBumpsStreakOnce() {
        var s = SalahStats()
        s.markPending("d1", "Asr", windowEnd: t0.addingTimeInterval(3600), now: t0)
        XCTAssertEqual(s.status("d1", "Asr"), .pending)
        XCTAssertTrue(s.markPrayed("d1", "Asr", windowEnd: t0.addingTimeInterval(3600), now: t0))
        XCTAssertFalse(s.markPrayed("d1", "Asr", windowEnd: t0.addingTimeInterval(3600), now: t0))
        XCTAssertEqual(s.status("d1", "Asr"), .onTime)
        XCTAssertEqual(s.streak, 1)
        XCTAssertEqual(s.bestStreak, 1)
    }

    func testUnconfirmedBecomesQadaAndResetsStreak() {
        var s = SalahStats()
        s.markPrayed("d1", "Dhuhr", windowEnd: t0, now: t0.addingTimeInterval(-10))
        s.markPending("d1", "Asr", windowEnd: t0.addingTimeInterval(60), now: t0)
        XCTAssertTrue(s.expire(now: t0).isEmpty)
        let missed = s.expire(now: t0.addingTimeInterval(61))
        XCTAssertEqual(missed.map(\.prayer), ["Asr"])
        XCTAssertEqual(s.streak, 0)
        XCTAssertEqual(s.bestStreak, 1)
        XCTAssertEqual(s.qada.map(\.id), ["d1|Asr"])
        s.makeUp("d1|Asr", now: t0)
        XCTAssertEqual(s.status("d1", "Asr"), .madeUp)
        XCTAssertTrue(s.qada.isEmpty)
    }

    func testLatePrayerDoesNotBumpStreak() {
        var s = SalahStats()
        s.markPrayed("d1", "Fajr", windowEnd: t0, now: t0.addingTimeInterval(10))
        XCTAssertEqual(s.status("d1", "Fajr"), .late)
        XCTAssertEqual(s.streak, 0)
    }

    func testWeekSummary() {
        var s = SalahStats()
        s.markPrayed("d1", "Fajr", windowEnd: t0, now: t0)
        s.markPrayed("d1", "Dhuhr", windowEnd: t0, now: t0.addingTimeInterval(5))
        s.markPrayed("d0", "Asr", windowEnd: t0, now: t0)
        let sum = s.summary(days: ["d1", "d2"])
        XCTAssertEqual(sum.onTime, 1)
        XCTAssertEqual(sum.prayed, 2)
        XCTAssertEqual(sum.total, 10)
    }

    func testStatsRoundTripJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nur-salah-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SalahStore(directory: dir)
        var s = SalahStats()
        s.markPrayed("2026-11-28", "Maghrib", windowEnd: t0, now: t0)
        store.save(s, SalahStore.statsFile)
        XCTAssertEqual(store.load(SalahStats.self, SalahStore.statsFile), s)
    }

    func testSettingsDecodeTolerant() throws {
        let s = try JSONDecoder().decode(SalahSettings.self, from: Data(#"{"lockMinutes":15}"#.utf8))
        XCTAssertEqual(s.lockMinutes, 15)
        XCTAssertEqual(s.calculationMethod, .moonsightingCommittee)
    }
}

@MainActor
final class SalahControllerTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nur-salah-\(UUID().uuidString)")
        NurBus.shared.kidsMode = false
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
        NurBus.shared.kidsMode = false
    }

    func makeController() -> (SalahController, InMemoryPINStorage) {
        let pins = InMemoryPINStorage()
        return (SalahController(store: SalahStore(directory: dir), pinStorage: pins), pins)
    }

    func testDefaultsToLondon() {
        let (c, _) = makeController()
        XCTAssertEqual(c.cityName, "London")
        XCTAssertEqual(c.today.count, 6)
        XCTAssertEqual(c.qiblaBearing, 119, accuracy: 1)
        XCTAssertFalse(c.hijriDateText.isEmpty)
        XCTAssertNotNil(c.next)
        XCTAssertEqual(c.tools.map(\.name),
                       ["get_prayer_times", "get_next_prayer", "get_qibla", "set_prayer_exception", "get_prayer_stats"])
    }

    func testExcusedIsPrivateAndPausesLocks() {
        let (c, _) = makeController()
        let r = c.applyException(.excused, days: 5)
        XCTAssertTrue(r.ok)
        XCTAssertTrue(c.exceptions.isExcused(Date()))
        XCTAssertTrue(c.exceptions.locksPaused(Date()))
        // nothing about it lands in the stats file
        let statsJSON = (try? String(contentsOf: dir.appendingPathComponent(SalahStore.statsFile), encoding: .utf8)) ?? ""
        XCTAssertFalse(statsJSON.lowercased().contains("excus"))
        XCTAssertTrue(c.stats.qada.isEmpty)
        c.endExcused()
        XCTAssertFalse(c.exceptions.isExcused(Date()))
    }

    func testKidsModeNeedsParentPIN() throws {
        let (c, _) = makeController()
        NurBus.shared.kidsMode = true
        XCTAssertFalse(c.applyException(.unwell).ok)                 // no PIN set yet
        try c.parentPIN.set("2468", confirm: "2468")
        XCTAssertFalse(c.applyException(.unwell).ok)                 // PIN missing
        XCTAssertFalse(c.applyException(.unwell, pin: "1357").ok)    // wrong PIN
        XCTAssertFalse(c.exceptions.isUnwell(Date()))
        XCTAssertTrue(c.applyException(.unwell, pin: "2468").ok)
        XCTAssertTrue(c.exceptions.isUnwell(Date()))
    }

    func testTravellingCombines() {
        let (c, _) = makeController()
        XCTAssertTrue(c.applyException(.travelling, days: 2, combine: true).ok)
        XCTAssertTrue(c.exceptions.combining(Date()))
        let day = c.dayTimes!.day
        XCTAssertEqual(c.lockPrayers(.dhuhr, day: day, now: Date()), [.dhuhr, .asr])
        XCTAssertEqual(c.lockPrayers(.isha, day: day, now: Date()), [.maghrib, .isha])
        XCTAssertEqual(c.lockPrayers(.fajr, day: day, now: Date()), [.fajr])
        XCTAssertEqual(c.windowEnd(.dhuhr, in: c.dayTimes!, now: Date()), c.dayTimes!.maghrib)
        c.endTravel()
        XCTAssertEqual(c.lockPrayers(.dhuhr, day: day, now: Date()), [.dhuhr])
    }

    func testBusySnoozeStaysInsideWindow() {
        let (c, _) = makeController()
        let r = c.applyException(.busy, until: Date().addingTimeInterval(30 * 60))
        XCTAssertTrue(r.ok, r.message)
        let target = c.contextTarget(now: Date())!
        let snooze = c.exceptions.snoozes[SalahStats.key(target.day, target.prayers[0].rawValue)]
        XCTAssertNotNil(snooze)
        XCTAssertLessThanOrEqual(snooze!, max(Date().addingTimeInterval(61), target.windowEnd.addingTimeInterval(-600)))
    }

    func testToolsReturnJSON() async throws {
        let tools = SalahController.shared.tools
        let qibla = try await tools.first { $0.name == "get_qibla" }!.run(inputJSON: "{}")
        XCTAssertTrue(qibla.contains("bearing_degrees"))
        let times = try await tools.first { $0.name == "get_prayer_times" }!.run(inputJSON: "{}")
        XCTAssertTrue(times.contains("Maghrib"))
        XCTAssertFalse(NurCardSink.shared.drain().isEmpty)
        let bad = try await tools.first { $0.name == "set_prayer_exception" }!.run(inputJSON: #"{"type":"nap"}"#)
        XCTAssertTrue(bad.contains("\"ok\":false"))
        XCTAssertEqual(SetPrayerExceptionTool.parseUntil("bad", now: Date()), nil)
        XCTAssertNotNil(SetPrayerExceptionTool.parseUntil("23:59", now: Date()))
    }
}
