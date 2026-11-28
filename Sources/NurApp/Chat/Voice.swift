import Foundation
import AVFoundation
import Speech
import NurCore

/// Spoken replies. Mood is `.talking` while speaking, then back to `.idle`.
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    @Published private(set) var speaking = false

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ markdown: String, kids: Bool) {
        stop()
        let text = Self.plain(markdown)
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = Self.bestVoice()
        u.rate = kids ? 0.46 : 0.5
        u.pitchMultiplier = kids ? 1.15 : 1.0
        speaking = true
        NurBus.shared.mood = .talking
        synth.speak(u)
    }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if speaking { done() }
    }

    private func done() {
        speaking = false
        if NurBus.shared.mood == .talking || NurBus.shared.mood == .thinking { NurBus.shared.mood = .idle }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in if !self.synth.isSpeaking { self.done() } }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.done() }
    }

    static func bestVoice() -> AVSpeechSynthesisVoice? {
        let lang = Locale.current.language.languageCode?.identifier == "en" ? Locale.current.identifier.replacingOccurrences(of: "_", with: "-") : "en-GB"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let sameLang = voices.filter { $0.language == lang }
        let pool = sameLang.isEmpty ? voices : sameLang
        return pool.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    /// Strip Markdown and symbols that read badly aloud.
    static func plain(_ md: String) -> String {
        var s = md
        s = s.replacingOccurrences(of: #"\*\*|__|\*|`|#+ "#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*[-•]\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "ﷺ", with: ", peace be upon him,")
        s = s.replacingOccurrences(of: "⚠️", with: "")
        s = s.unicodeScalars.filter { !($0.properties.isEmojiPresentation) }.map(String.init).joined()
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Push-to-talk speech recognition. Mood is `.listening` while recording.
@MainActor
final class Listener: ObservableObject {
    static let shared = Listener()

    @Published private(set) var listening = false
    @Published private(set) var transcript = ""
    @Published private(set) var problem: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recogTask: SFSpeechRecognitionTask?
    private var recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-GB"))

    /// Microphone/Speech need the Info.plist usage strings, so voice only works from the .app bundle.
    var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil }

    func start() {
        guard !listening else { return }
        guard available else { problem = "Voice needs the app bundle: run scripts/run.sh"; return }
        problem = nil
        transcript = ""
        Speaker.shared.stop()
        Self.requestPermissions { result in
            Task { @MainActor in
                let me = Listener.shared
                switch result {
                case .ok: me.beginRecording()
                case .noSpeech: me.problem = "Allow Speech Recognition in System Settings → Privacy."; me.cancel()
                case .noMic: me.problem = "Allow the microphone in System Settings → Privacy."; me.cancel()
                }
            }
        }
        listening = true
        NurBus.shared.mood = .listening
    }

    private func beginRecording() {
        guard listening else { return }   // released before permission came back
        guard let recognizer, recognizer.isAvailable else { problem = "Speech recognition isn't available right now."; cancel(); return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(req))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            problem = "Couldn't start the microphone."
            cancel()
            return
        }
        recogTask = recognizer.recognitionTask(with: req, resultHandler: Self.resultHandler { text in
            Task { @MainActor in Listener.shared.transcript = text }
        })
    }

    /// Stop and return what was heard (after a short grace period for the final words).
    func stop() async -> String {
        guard listening else { return transcript }
        request?.endAudio()
        try? await Task.sleep(nanoseconds: 600_000_000)
        teardown()
        return transcript
    }

    func cancel() {
        teardown()
        transcript = ""
    }

    enum Permission: Sendable { case ok, noSpeech, noMic }

    // Callbacks below run on background queues, so they are built outside the main actor.
    nonisolated static func requestPermissions(_ done: @escaping @Sendable (Permission) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { done(.noSpeech); return }
            AVCaptureDevice.requestAccess(for: .audio) { ok in done(ok ? .ok : .noMic) }
        }
    }

    nonisolated static func tapBlock(_ req: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in req.append(buffer) }
    }

    nonisolated static func resultHandler(_ onText: @escaping @Sendable (String) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, _ in if let t = result?.bestTranscription.formattedString { onText(t) } }
    }

    private func teardown() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        recogTask?.cancel()
        recogTask = nil
        request = nil
        listening = false
        if NurBus.shared.mood == .listening { NurBus.shared.mood = .idle }
    }
}
