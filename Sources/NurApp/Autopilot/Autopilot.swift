// Autopilot: Nur acts on its own through the Muslim day. Fully offline.
// A 30 s tick checks today's prayer times and the Hijri date, and drops a NurNudge
// when a routine's moment arrives. NurApp calls `Autopilot.shared.start()` once.
import AppKit
import Foundation
import NurCore
import NurSalah

@MainActor
final class Autopilot {
    static let shared = Autopilot()

    static let enabledKey = "nur.autopilot.enabled"

    private var timer: Timer?
    private var demoTasks: [Task<Void, Never>] = []
    /// A routine fires if "now" is within this many seconds after its moment.
    private let window: TimeInterval = 5 * 60

    private init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 30, repeats: true) { _ in
            Task { @MainActor in Autopilot.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Autopilot.shared.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Demo

    /// Three different nudges, 7 s apart, so judges see Autopilot immediately.
    func runDemo() {
        demoTasks.forEach { $0.cancel() }
        let steps: [@MainActor () -> Void] = [
            { Autopilot.shared.nudgeKahf(id: "demo.kahf") },
            { Autopilot.shared.nudgePrayerSoon(id: "demo.prayer", name: "Asr", minutes: 15) },
            { Autopilot.shared.nudgeSunnahFast(id: "demo.fast", tomorrow: "Monday") },
        ]
        demoTasks = steps.enumerated().map { i, step in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(i) * 7_000_000_000)
                guard !Task.isCancelled else { return }
                step()
            }
        }
    }

    // MARK: - Tick

    private func tick(now: Date = Date()) {
        guard isEnabled else { return }
        let salah = SalahController.shared
        var slots = salah.today
        if let next = salah.next, !slots.contains(next) { slots.append(next) }
        guard !slots.isEmpty else { return }

        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: now) // 1 = Sunday ... 6 = Friday
        let isFriday = weekday == 6
        let hijri = Calendar(identifier: .islamicUmmAlQura)
        let hDay = hijri.component(.day, from: now)
        let hMonth = hijri.component(.month, from: now)
        let dayKey = Self.dayKey(now)

        func time(_ name: String) -> Date? {
            // Prefer the slot that falls on today's civil date; else the next upcoming one.
            let named = slots.filter { $0.name == name }
            return (named.first { cal.isDate($0.time, inSameDayAs: now) } ?? named.first)?.time
        }
        func due(_ moment: Date?) -> Bool {
            guard let moment else { return false }
            let d = now.timeIntervalSince(moment)
            return d >= 0 && d < window
        }

        // 15 min before each prayer.
        for slot in slots where ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"].contains(slot.name) {
            if due(slot.time.addingTimeInterval(-15 * 60)) {
                let name = (isFriday && slot.name == "Dhuhr" && cal.isDate(slot.time, inSameDayAs: now)) ? "Jumu'ah" : slot.name
                nudgePrayerSoon(id: "auto.pre.\(slot.name).\(Self.dayKey(slot.time))", name: name, minutes: 15)
            }
        }

        // After Fajr: morning adhkar + ayah of the day.
        if due(time("Fajr")?.addingTimeInterval(10 * 60)) {
            nudgeMorning(id: "auto.morning.\(dayKey)", now: now)
        }

        // After Asr: evening adhkar.
        if due(time("Asr")?.addingTimeInterval(15 * 60)) {
            nudgeEvening(id: "auto.evening.\(dayKey)")
        }

        // Friday.
        if isFriday {
            if let sunrise = time("Sunrise"), due(sunrise.addingTimeInterval(45 * 60)) {
                nudgeKahf(id: "auto.kahf.\(dayKey)")
            }
            if due(time("Dhuhr")?.addingTimeInterval(-60 * 60)) {
                nudgeJumuah(id: "auto.jumuah.\(dayKey)")
            }
            // The last hour of Friday, before Maghrib.
            if due(time("Maghrib")?.addingTimeInterval(-60 * 60)) {
                nudgeFridayDua(id: "auto.fridaydua.\(dayKey)")
            }
        }

        // Sunday / Wednesday after Isha: tomorrow is a sunnah fast.
        if weekday == 1 || weekday == 4, due(time("Isha")?.addingTimeInterval(20 * 60)) {
            nudgeSunnahFast(id: "auto.fast.\(dayKey)", tomorrow: weekday == 1 ? "Monday" : "Thursday")
        }

        // Hijri 12th after Maghrib: the white days start tomorrow.
        if hDay == 12, due(time("Maghrib")?.addingTimeInterval(20 * 60)) {
            nudgeWhiteDays(id: "auto.white.\(dayKey)")
        }

        // Ramadan.
        if hMonth == 9 {
            for slot in slots where slot.name == "Fajr" {
                if due(slot.time.addingTimeInterval(-30 * 60)) {
                    nudgeSuhoor(id: "auto.suhoor.\(Self.dayKey(slot.time))")
                }
            }
            if due(time("Maghrib")?.addingTimeInterval(-10 * 60)) {
                nudgeIftar(id: "auto.iftar.\(dayKey)")
            }
        }
    }

    // MARK: - Nudges

    private func nudgePrayerSoon(id: String, name: String, minutes: Int) {
        let title = "\(name) in \(minutes) min"
        let body = "Wrap up what you're doing and make wudu."
        NurNudge.shared.show(id: id, mood: .prayerSoon, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .prayerSoon)])
    }

    private func nudgeMorning(id: String, now: Date) {
        let ayah = Self.ayahOfTheDay(now)
        NurNudge.shared.show(
            id: id, mood: .waking, title: "Good morning. Time for the morning adhkar",
            body: "Ayah of the day: \"\(ayah.text)\" (Qur'an \(ayah.ref))",
            actions: [
                .init("Read ayah") { Self.open("https://quran.com/\(ayah.ref)") },
                snooze(id: id, title: "Morning adhkar", body: "A gentle reminder for your morning adhkar.", mood: .waking),
            ], seconds: 30)
    }

    private func nudgeEvening(id: String) {
        let title = "Evening adhkar"
        let body = "Asr is done. A few minutes of the evening adhkar before Maghrib."
        NurNudge.shared.show(id: id, mood: .purring, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .purring)])
    }

    private func nudgeKahf(id: String) {
        let title = "Jumu'ah Mubarak. Read Surah Al-Kahf"
        let body = "It's Friday. Set aside some time today for Surah Al-Kahf."
        NurNudge.shared.show(id: id, mood: .talking, title: title, body: body, arabic: "سُورَةُ الكَهْف",
                             actions: [.init("Read Al-Kahf") { Self.open("https://quran.com/18") },
                                       snooze(id: id, title: title, body: body, mood: .talking)],
                             seconds: 25)
    }

    private func nudgeJumuah(id: String) {
        let title = "Jumu'ah in about an hour"
        let body = "Take a ghusl, wear your best clothes, and head to the masjid early."
        NurNudge.shared.show(id: id, mood: .prayerSoon, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .prayerSoon)], seconds: 25)
    }

    private func nudgeFridayDua(id: String) {
        let title = "The last hour of Friday"
        let body = "The final hour before Maghrib on Friday is a time to make dua. Ask Allah for what you need."
        NurNudge.shared.show(id: id, mood: .talking, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .talking)], seconds: 25)
    }

    private func nudgeSunnahFast(id: String, tomorrow: String) {
        let title = "Tomorrow is \(tomorrow), a sunnah fast"
        let body = "Set your intention and plan suhoor. Deeds are presented to Allah on Mondays and Thursdays (Jami at-Tirmidhi 747)."
        NurNudge.shared.show(id: id, mood: .talking, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: "Set your intention and plan suhoor.", mood: .talking)],
                             seconds: 25)
    }

    private func nudgeWhiteDays(id: String) {
        let title = "The white days start tomorrow"
        let body = "The 13th, 14th and 15th of the Hijri month are the sunnah white days of fasting. Plan your suhoor."
        NurNudge.shared.show(id: id, mood: .talking, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .talking)], seconds: 25)
    }

    private func nudgeSuhoor(id: String) {
        let title = "Suhoor: Fajr in 30 min"
        let body = "Eat and drink now, there is blessing in suhoor. Make your intention to fast."
        NurNudge.shared.show(id: id, mood: .waking, title: title, body: body,
                             actions: [snooze(id: id, title: title, body: body, mood: .waking)], seconds: 30)
    }

    private func nudgeIftar(id: String) {
        NurNudge.shared.show(
            id: id, mood: .talking, title: "Iftar in 10 min",
            body: "When you break your fast: \"The thirst has gone, the veins are moistened, and the reward is confirmed, if Allah wills.\" (Sunan Abi Dawud 2357)",
            arabic: "ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ وَثَبَتَ الْأَجْرُ إِنْ شَاءَ اللَّهُ",
            seconds: 40)
    }

    // MARK: - Helpers

    private func snooze(id: String, title: String, body: String, mood: NurMood) -> NurNudge.Action {
        .init("Remind me in 10 min") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 600) {
                MainActor.assumeIsolated {
                    NurNudge.shared.show(id: "\(id).snooze.\(Int(Date().timeIntervalSince1970))",
                                         mood: mood, title: title, body: body)
                }
            }
        }
    }

    private static func open(_ url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    struct Ayah { let text: String; let ref: String }

    /// Sahih International wording. `ref` doubles as the quran.com path.
    static let ayahs: [Ayah] = [
        Ayah(text: "So remember Me; I will remember you. And be grateful to Me and do not deny Me.", ref: "2:152"),
        Ayah(text: "O you who have believed, seek help through patience and prayer. Indeed, Allah is with the patient.", ref: "2:153"),
        Ayah(text: "Allah does not charge a soul except [with that within] its capacity.", ref: "2:286"),
        Ayah(text: "Unquestionably, by the remembrance of Allah hearts are assured.", ref: "13:28"),
        Ayah(text: "And say, \"My Lord, increase me in knowledge.\"", ref: "20:114"),
        Ayah(text: "And your Lord says, \"Call upon Me; I will respond to you.\"", ref: "40:60"),
        Ayah(text: "And whoever relies upon Allah - then He is sufficient for him.", ref: "65:3"),
        Ayah(text: "For indeed, with hardship [will be] ease.", ref: "94:5"),
        Ayah(text: "Indeed, with hardship [will be] ease.", ref: "94:6"),
        Ayah(text: "Say, \"O My servants who have transgressed against themselves [by sinning], do not despair of the mercy of Allah.\"", ref: "39:53"),
    ]

    static func ayahOfTheDay(_ date: Date) -> Ayah {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return ayahs[day % ayahs.count]
    }
}
