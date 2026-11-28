// Agent tools exposed through SalahController.shared.tools.
import Foundation
import NurCore

private func json(_ obj: Any) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          let s = String(data: d, encoding: .utf8) else { return "{}" }
    return s
}

private func parseInput(_ s: String) -> [String: Any] {
    guard let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
    return o
}

private let iso: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = .current
    return f
}()

@MainActor private func slotJSON(_ s: PrayerSlot) -> [String: Any] {
    ["name": s.name, "time": SalahController.clock(s.time), "iso": iso.string(from: s.time)]
}

struct GetPrayerTimesTool: NurAgentTool {
    let name = "get_prayer_times"
    let description = "Today's prayer times (Fajr, Sunrise, Dhuhr, Asr, Maghrib, Isha) for the user's location, plus the Hijri date and calculation method. Also shows a prayer-times card in the chat."
    let inputSchemaJSON = #"{"type":"object","properties":{}}"#

    func run(inputJSON: String) async throws -> String {
        await MainActor.run {
            let c = SalahController.shared
            NurCardSink.shared.post(.prayerTimes(c.today))
            return json([
                "location": c.cityName,
                "hijri_date": c.hijriDateText,
                "method": SalahSettings.methodName(c.settings.calculationMethod),
                "asr": c.settings.hanafiAsr ? "Hanafi" : "Shafi (standard)",
                "times": c.today.map(slotJSON),
            ])
        }
    }
}

struct GetNextPrayerTool: NurAgentTool {
    let name = "get_next_prayer"
    let description = "The next prayer and how long until it starts."
    let inputSchemaJSON = #"{"type":"object","properties":{}}"#

    func run(inputJSON: String) async throws -> String {
        await MainActor.run {
            let c = SalahController.shared
            guard let n = c.next else { return json(["error": "No prayer times available"]) }
            var out = slotJSON(n)
            out["in"] = SalahText.shortDuration(n.time.timeIntervalSinceNow)
            out["minutes_until"] = Int(ceil(n.time.timeIntervalSinceNow / 60))
            if let cur = c.currentFard(now: Date()) { out["current_prayer"] = cur.rawValue }
            return json(out)
        }
    }
}

struct GetQiblaTool: NurAgentTool {
    let name = "get_qibla"
    let description = "Qibla direction (degrees clockwise from true north) for the user's location."
    let inputSchemaJSON = #"{"type":"object","properties":{}}"#

    func run(inputJSON: String) async throws -> String {
        await MainActor.run {
            let c = SalahController.shared
            return json([
                "bearing_degrees": (c.qiblaBearing * 10).rounded() / 10,
                "direction": PrayerCalculator.compassName(c.qiblaBearing),
                "text": PrayerCalculator.qiblaText(c.qiblaBearing),
                "location": c.cityName,
            ])
        }
    }
}

struct SetPrayerExceptionTool: NurAgentTool {
    let name = "set_prayer_exception"
    let description = """
    Change how Nur handles the salah lock. type: "excused" (private, pauses locks for `days`, never recorded), \
    "unwell" (pauses locks for today), "travelling" (qasr/jam' for `days`; `combine` joins Dhuhr+Asr and Maghrib+Isha), \
    "busy" (exam or meeting: snooze the current/next prayer until `until`, local "HH:mm" or ISO 8601), \
    "already_prayed" (mark `prayer` as prayed, e.g. at the masjid), "clear" (end excused/unwell/travelling). \
    In Kids mode every exception needs the parent's `pin`. Never ask the user why they are excused.
    """
    let inputSchemaJSON = #"""
    {"type":"object","properties":{
      "type":{"type":"string","enum":["excused","unwell","travelling","busy","already_prayed","clear"]},
      "days":{"type":"integer","minimum":1,"maximum":30},
      "until":{"type":"string","description":"For busy: local time HH:mm or ISO 8601"},
      "combine":{"type":"boolean"},
      "prayer":{"type":"string","enum":["Fajr","Dhuhr","Asr","Maghrib","Isha"]},
      "pin":{"type":"string","description":"Parent PIN (Kids mode only)"}
    },"required":["type"]}
    """#

    static func parseUntil(_ s: String?, now: Date) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let parts = s.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2 else { return nil }
        var d = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: now)
        if let x = d, x < now { d = Calendar.current.date(byAdding: .day, value: 1, to: x) }
        return d
    }

    func run(inputJSON: String) async throws -> String {
        let input = parseInput(inputJSON)
        let type = (input["type"] as? String ?? "").lowercased()
        let days = (input["days"] as? Int) ?? (input["days"] as? Double).map { Int($0) }
        let pin = input["pin"] as? String
        let combine = input["combine"] as? Bool
        let untilStr = input["until"] as? String
        let prayerName = input["prayer"] as? String
        return await MainActor.run {
            let c = SalahController.shared
            switch type {
            case "already_prayed":
                guard let p = prayerName.flatMap(SalahPrayer.init(name:)) ?? c.currentFard(now: Date()) else {
                    return json(["ok": false, "message": "Which prayer?"])
                }
                let ok = c.markPrayed(p)
                return json(["ok": ok, "message": ok ? "Marked \(p.rawValue) as prayed. May Allah accept it." : "\(p.rawValue) hasn't started yet, or was already marked."])
            case "clear":
                let auth = ExceptionGate.authorize(kidsMode: NurBus.shared.kidsMode, pin: pin, parentPIN: c.parentPIN)
                guard auth == .allowed else { return json(["ok": false, "message": ExceptionGate.message(auth)]) }
                c.endExcused(); c.endUnwell(); c.endTravel()
                return json(["ok": true, "message": "Back to normal reminders and locks."])
            default:
                guard let e = SalahException(rawValue: type) else {
                    return json(["ok": false, "message": "Unknown exception type \(type)."])
                }
                let r = c.applyException(e, days: days, until: Self.parseUntil(untilStr, now: Date()), combine: combine, pin: pin)
                return json(["ok": r.ok, "message": r.message])
            }
        }
    }
}

struct GetPrayerStatsTool: NurAgentTool {
    let name = "get_prayer_stats"
    let description = "The user's gentle prayer stats: today's progress, current streak, this week's on-time count and the missed prayers to make up (qada)."
    let inputSchemaJSON = #"{"type":"object","properties":{}}"#

    func run(inputJSON: String) async throws -> String {
        await MainActor.run {
            let c = SalahController.shared
            let now = Date()
            let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }.map { PrayerCalculator.dayKey($0) }
            let week = c.stats.summary(days: days)
            let todayKey = PrayerCalculator.dayKey(now)
            let todayDone = SalahPrayer.allCases.filter { c.stats.status(todayKey, $0.rawValue)?.counted == true }.map(\.rawValue)
            return json([
                "today_prayed": todayDone,
                "streak": c.stats.streak,
                "best_streak": c.stats.bestStreak,
                "week_on_time": week.onTime,
                "week_prayed": week.prayed,
                "week_total": week.total,
                "qada": c.stats.qada.map { ["day": $0.day, "prayer": $0.prayer] },
            ])
        }
    }
}
