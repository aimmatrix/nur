// Settings for prayer times, the lock, the parent PIN and gentle stats.
import Adhan
import NurCore
import SwiftUI

public struct SalahSettingsView: View {
    @ObservedObject private var c = SalahController.shared
    @ObservedObject private var bus = NurBus.shared
    @State private var cityQuery = ""
    @State private var latText = ""
    @State private var lonText = ""
    @State private var locationMessage: String?
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var currentPIN = ""
    @State private var pinMessage: String?
    @State private var pinIsSet = false

    public init() {}

    private func binding<T>(_ kp: WritableKeyPath<SalahSettings, T>) -> Binding<T> {
        Binding(get: { c.settings[keyPath: kp] }, set: { v in c.updateSettings { $0[keyPath: kp] = v } })
    }

    public var body: some View {
        Form {
            Section("Prayer times") {
                Picker("Calculation method", selection: binding(\.method)) {
                    ForEach(CalculationMethod.allCases.filter { $0 != .other }, id: \.rawValue) { m in
                        Text(SalahSettings.methodName(m)).tag(m.rawValue)
                    }
                }
                Picker("Asr", selection: binding(\.hanafiAsr)) {
                    Text("Standard (Shafi, Maliki, Hanbali)").tag(false)
                    Text("Hanafi").tag(true)
                }
                LabeledContent("Hijri date", value: c.hijriDateText)
                ForEach(c.today, id: \.self) { s in
                    LabeledContent(s.name, value: SalahController.clock(s.time))
                }
            }

            Section("Location") {
                Toggle("Use my current location", isOn: binding(\.useCurrentLocation))
                LabeledContent("Now using", value: "\(c.cityName) (\(String(format: "%.3f", c.latitude)), \(String(format: "%.3f", c.longitude)))")
                LabeledContent("Qibla", value: PrayerCalculator.qiblaText(c.qiblaBearing))
                HStack {
                    TextField("City (e.g. Birmingham)", text: $cityQuery)
                    Button("Set city") {
                        let q = cityQuery
                        SalahLocation.resolveCity(q) { r in
                            if let r {
                                c.setManualLocation(lat: r.0, lon: r.1, name: r.2)
                                locationMessage = "Using \(r.2)."
                            } else {
                                locationMessage = "Couldn't find \(q). Try coordinates."
                            }
                        }
                    }
                    .disabled(cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    TextField("Latitude", text: $latText)
                    TextField("Longitude", text: $lonText)
                    Button("Set coordinates") {
                        if let lat = Double(latText), let lon = Double(lonText), abs(lat) <= 90, abs(lon) <= 180 {
                            c.setManualLocation(lat: lat, lon: lon, name: nil)
                            locationMessage = "Using \(lat), \(lon)."
                        } else {
                            locationMessage = "Those coordinates don't look right."
                        }
                    }
                }
                if let locationMessage { Text(locationMessage).font(.caption).foregroundStyle(.secondary) }
            }

            Section("Salah lock") {
                Toggle("Lock the screen at prayer time", isOn: binding(\.locksEnabled))
                Picker("Lock for", selection: binding(\.lockMinutes)) {
                    ForEach(SalahSettings.lockChoices, id: \.self) { Text("\($0) minutes").tag($0) }
                }
                Stepper("Warn \(c.settings.warningMinutes == 0 ? "off" : "\(c.settings.warningMinutes) min before")",
                        value: binding(\.warningMinutes), in: 0...30, step: 5)
                Picker("At prayer time", selection: binding(\.sound)) {
                    ForEach(SalahSoundMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if c.settings.sound == .adhan {
                    Text("Put an adhan.m4a or adhan.mp3 in ~/Library/Application Support/Nur. Without it, Nur plays the soft chime.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Escape hatch: ⌘⌥⇧L, or hold “Emergency unlock” for 3 seconds. Nur won't lock during calls or full-screen presentations; it nudges instead.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Try it: simulate a prayer in 30 seconds") { c.simulatePrayer(inSeconds: 30) }
            }

            exceptionsSection

            Section("Parent PIN (Kids mode)") {
                Toggle("Kids mode", isOn: $bus.kidsMode)
                Text(pinIsSet ? "A parent PIN is set. In Kids mode, exceptions need it." : "No PIN yet. Set one so exceptions in Kids mode need a parent.")
                    .font(.caption).foregroundStyle(.secondary)
                if pinIsSet { SecureField("Current PIN", text: $currentPIN) }
                SecureField("New PIN (4–8 digits)", text: $newPIN)
                SecureField("Confirm new PIN", text: $confirmPIN)
                HStack {
                    Button(pinIsSet ? "Change PIN" : "Set PIN") {
                        do {
                            try c.parentPIN.set(newPIN, confirm: confirmPIN, current: currentPIN)
                            pinMessage = "PIN saved in your Keychain."
                            newPIN = ""; confirmPIN = ""; currentPIN = ""
                        } catch let e as PINError {
                            pinMessage = e == .badFormat ? "Use 4 to 8 digits." : e == .mismatch ? "The PINs don't match." : "The current PIN isn't right."
                        } catch { pinMessage = "Couldn't save the PIN." }
                        pinIsSet = c.parentPIN.isSet
                    }
                    if pinIsSet {
                        Button("Remove PIN", role: .destructive) {
                            do { try c.parentPIN.clear(current: currentPIN); pinMessage = "PIN removed."; currentPIN = "" }
                            catch { pinMessage = "Enter the current PIN to remove it." }
                            pinIsSet = c.parentPIN.isSet
                        }
                    }
                }
                if let pinMessage { Text(pinMessage).font(.caption).foregroundStyle(.secondary) }
            }

            statsSection
        }
        .formStyle(.grouped)
        .onAppear {
            pinIsSet = c.parentPIN.isSet
            if let lat = c.settings.manualLatitude, let lon = c.settings.manualLongitude {
                latText = String(format: "%.4f", lat); lonText = String(format: "%.4f", lon)
            }
        }
    }

    @ViewBuilder private var exceptionsSection: some View {
        let now = Date()
        if c.exceptions.isExcused(now) || c.exceptions.isTravelling(now) || c.exceptions.isUnwell(now) {
            Section("Right now") {
                if let d = c.exceptions.excusedUntil, c.exceptions.isExcused(now) {
                    HStack { Text("Excused until \(SalahController.dayName(d))"); Spacer(); Button("End now") { c.endExcused() } }
                }
                if c.exceptions.isUnwell(now) {
                    HStack { Text("Unwell: locks paused today"); Spacer(); Button("I'm better") { c.endUnwell() } }
                }
                if let d = c.exceptions.travelUntil, c.exceptions.isTravelling(now) {
                    HStack {
                        Text("Travelling until \(SalahController.dayName(d))\(c.exceptions.combineWhileTravelling ? ", combining" : "")")
                        Spacer()
                        Button("I'm home") { c.endTravel() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var statsSection: some View {
        let now = Date()
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }.map { PrayerCalculator.dayKey($0) }
        let week = c.stats.summary(days: days)
        Section("Your salah") {
            LabeledContent("Streak", value: "\(c.stats.streak) prayer\(c.stats.streak == 1 ? "" : "s") (best \(c.stats.bestStreak))")
            LabeledContent("This week", value: "\(week.onTime)/\(week.total) on time")
            let qada = c.stats.qada
            if qada.isEmpty {
                Text("No missed prayers to make up. Alhamdulillah.").foregroundStyle(.secondary)
            } else {
                Text("Missed prayers to make up (qada)").font(.headline)
                ForEach(qada) { r in
                    HStack {
                        Text("\(r.prayer), \(r.day)")
                        Spacer()
                        Button("I did pray it") { c.didPrayQada(r.id) }
                        Button("Made up") { c.makeUpQada(r.id) }
                    }
                }
            }
        }
    }
}
