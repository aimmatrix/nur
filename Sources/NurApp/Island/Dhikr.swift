import AppKit
import CoreGraphics
import NurCore

/// A dhikr the counter can track. Sources are well-known authentic references; the virtue lines
/// are short paraphrases, not quotations.
struct Dhikr: Identifiable, Equatable {
    let id: String
    let name: String            // short label on the pill
    let arabic: String
    let transliteration: String
    let meaning: String
    let virtue: String          // why it's recommended (paraphrase)
    let source: String          // reference
    let target: Int
    /// For the after-prayer tasbih: three phases of 33.
    var phases: [String]? = nil

    static let afterPrayer = Dhikr(
        id: "after-prayer", name: "Tasbih 33×3",
        arabic: "سُبْحَانَ اللهِ · الْحَمْدُ لِلّٰهِ · اللهُ أَكْبَرُ",
        transliteration: "SubhanAllah · Alhamdulillah · Allahu Akbar",
        meaning: "Glory be to Allah · All praise is for Allah · Allah is the Greatest",
        virtue: "33 of each after the prayer, completed to 100 with La ilaha illallah.",
        source: "Sahih Muslim 597", target: 99,
        phases: ["SubhanAllah", "Alhamdulillah", "Allahu Akbar"])

    static let all: [Dhikr] = [
        afterPrayer,
        Dhikr(id: "subhanallahi-wa-bihamdihi", name: "SubhanAllahi wa bihamdihi",
              arabic: "سُبْحَانَ اللهِ وَبِحَمْدِهِ",
              transliteration: "SubhanAllahi wa bihamdihi",
              meaning: "Glory be to Allah, and all praise is His",
              virtue: "Said 100 times a day, sins are wiped away even if they were like the foam of the sea.",
              source: "Sahih al-Bukhari 6405", target: 100),
        Dhikr(id: "two-light-words", name: "SubhanAllahil 'Azim",
              arabic: "سُبْحَانَ اللهِ وَبِحَمْدِهِ، سُبْحَانَ اللهِ الْعَظِيمِ",
              transliteration: "SubhanAllahi wa bihamdihi, SubhanAllahil 'Azim",
              meaning: "Glory be to Allah and His is the praise; glory be to Allah, the Magnificent",
              virtue: "Two phrases light on the tongue, heavy on the scale, and beloved to the Most Merciful.",
              source: "Sahih al-Bukhari 7563", target: 33),
        Dhikr(id: "istighfar", name: "Astaghfirullah",
              arabic: "أَسْتَغْفِرُ اللهَ وَأَتُوبُ إِلَيْهِ",
              transliteration: "Astaghfirullaha wa atubu ilayh",
              meaning: "I seek Allah's forgiveness and turn to Him in repentance",
              virtue: "The Prophet ﷺ sought forgiveness more than seventy times a day.",
              source: "Sahih al-Bukhari 6307", target: 70),
        Dhikr(id: "la-hawla", name: "La hawla wa la quwwata",
              arabic: "لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ",
              transliteration: "La hawla wa la quwwata illa billah",
              meaning: "There is no power and no strength except with Allah",
              virtue: "A treasure from the treasures of Paradise.",
              source: "Sahih Muslim 2704", target: 33),
        Dhikr(id: "salawat", name: "Salawat",
              arabic: "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ",
              transliteration: "Allahumma salli 'ala Muhammad",
              meaning: "O Allah, send blessings upon Muhammad",
              virtue: "Whoever sends one blessing on the Prophet ﷺ, Allah sends ten upon them.",
              source: "Sahih Muslim 408", target: 10),
        Dhikr(id: "tahlil", name: "La ilaha illallah",
              arabic: "لَا إِلٰهَ إِلَّا اللهُ",
              transliteration: "La ilaha illallah",
              meaning: "There is no god but Allah",
              virtue: "The best remembrance is La ilaha illallah.",
              source: "Jami' at-Tirmidhi 3383", target: 100),
        Dhikr(id: "hasbunallah", name: "Hasbunallah",
              arabic: "حَسْبُنَا اللهُ وَنِعْمَ الْوَكِيلُ",
              transliteration: "Hasbunallahu wa ni'mal wakil",
              meaning: "Allah is enough for us, and He is the best to rely on",
              virtue: "What the believers said when they were afraid, and their faith increased.",
              source: "Quran 3:173", target: 7),
    ]

    static func byID(_ id: String?) -> Dhikr { all.first { $0.id == id } ?? afterPrayer }
}

// MARK: - Break reminder

/// "You've been working for a while" → a short break with a dhikr suggestion.
/// Counts continuous activity; 5 idle minutes reset the session. Settings: General → Break reminders.
@MainActor
final class BreakReminder {
    static let shared = BreakReminder()

    static let enabledKey = "breakReminders"
    static let minutesKey = "breakMinutes"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var minutes: Int { max(10, UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 50) }

    private var sessionStart = Date()
    private var snoozedUntil: Date?
    private var timer: Timer?
    private var suggestionIndex = Int.random(in: 1..<Dhikr.all.count)
    private(set) var workedMinutes = 0

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { BreakReminder.shared.check() }
        }
    }

    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func check() {
        let now = Date()
        if idleSeconds() > 5 * 60 { sessionStart = now; return }   // they already stepped away
        guard Self.enabled else { return }
        if let s = snoozedUntil, now < s { return }
        let bus = NurBus.shared
        // Never interrupt a salah lock, an open chat, or the user hovering the island.
        guard bus.island == .rest, ![.prayer, .prayerSoon, .prayed].contains(bus.mood) else { return }
        guard now.timeIntervalSince(sessionStart) >= Double(Self.minutes * 60) else { return }
        present(workedMinutes: Int(now.timeIntervalSince(sessionStart) / 60))
    }

    /// Shows the break card now (also used by the Demo menu).
    func present(workedMinutes: Int? = nil) {
        self.workedMinutes = workedMinutes ?? Self.minutes
        let model = IslandController.shared.model
        model.breakSuggestion = nextSuggestion()
        NurBus.shared.island = .peek
        NurBus.shared.mood = .waking
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    func nextSuggestion() -> Dhikr {
        let pool = Array(Dhikr.all.dropFirst())
        suggestionIndex = (suggestionIndex + 1) % pool.count
        return pool[suggestionIndex]
    }

    /// The user took the break (started the dhikr) or dismissed it: a fresh session starts now.
    func finished() { sessionStart = Date(); snoozedUntil = nil }

    func snooze(minutes: Int = 10) { snoozedUntil = Date().addingTimeInterval(Double(minutes * 60)) }
}
