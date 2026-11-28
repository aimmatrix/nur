import Foundation
import AppKit
import Security
import CryptoKit
import SwiftUI
import NurCore
import NurSalah

/// Generic-password Keychain helper. Values are never logged.
enum Keychain {
    static let service = "dev.deendevelopers.nur"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    @discardableResult
    static func set(_ account: String, _ value: String?) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// Keys provisioned outside the app (e.g. by a developer script) live in
/// ~/Library/Application Support/Nur/secrets.json, mode 0600: {"anthropic": "...", "parallel": "..."}.
/// Keychain items made by another tool make macOS ask for the login password on every ad-hoc rebuild,
/// so this file is checked first. Values are never logged. The file is ignored unless only the owner can read it.
enum LocalSecrets {
    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Nur/secrets.json")
    }

    static func get(_ name: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let perms = attrs[.posixPermissions] as? NSNumber, perms.intValue & 0o077 == 0,
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let v = dict[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
        return v
    }
}

/// Persistent app preferences (UserDefaults) + secrets (Keychain). Applies itself to NurBus.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let defaultModel = "claude-opus-5-5"
    static let modelPresets = ["claude-opus-5-5", "claude-fable-5-2", "claude-sonnet-5-5", "claude-haiku-5-5"]

    private let d = UserDefaults.standard

    @Published var model: String { didSet { d.set(model, forKey: "model"); LLMWiring.refresh() } }
    @Published var effort: String { didSet { d.set(effort, forKey: "effort") } }
    @Published var speakReplies: Bool { didSet { d.set(speakReplies, forKey: "speakReplies") } }
    @Published var furHex: String { didSet { d.set(furHex, forKey: "furHex"); NurBus.shared.appearance.fur = furHex } }
    @Published var kidsMode: Bool {
        didSet {
            d.set(kidsMode, forKey: "kidsMode")
            NurBus.shared.kidsMode = kidsMode
            NurBus.shared.appearance.kitten = kidsMode
        }
    }
    /// Bumped whenever the API key changes so views refresh their status line.
    @Published private(set) var keyRevision = 0

    private init() {
        model = d.string(forKey: "model") ?? Self.defaultModel
        effort = d.string(forKey: "effort") ?? "medium"
        speakReplies = d.object(forKey: "speakReplies") as? Bool ?? true
        furHex = d.string(forKey: "furHex") ?? NurAppearance.default.fur
        kidsMode = d.bool(forKey: "kidsMode")
    }

    /// Push persisted values into the shared bus (call once at launch).
    func apply() {
        NurBus.shared.appearance.fur = furHex
        NurBus.shared.kidsMode = kidsMode
        NurBus.shared.appearance.kitten = kidsMode
    }

    // MARK: API key

    enum KeySource { case environment, file, keychain, none }

    var keySource: KeySource {
        if let env = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !env.isEmpty { return .environment }
        if LocalSecrets.get("anthropic") != nil { return .file }
        if Keychain.get("anthropic-api-key") != nil { return .keychain }
        return .none
    }

    /// The key to use: env var, then the local secrets file, then Keychain.
    var apiKey: String? {
        if let env = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty { return env }
        if let k = LocalSecrets.get("anthropic") { return k }
        return Keychain.get("anthropic-api-key")
    }

    func saveAPIKey(_ key: String?) {
        Keychain.set("anthropic-api-key", key?.trimmingCharacters(in: .whitespacesAndNewlines))
        keyRevision += 1
        LLMWiring.refresh()
    }

    // MARK: Parent PIN (kids mode)
    // One PIN for the whole app: the salah module owns it (Settings → Salah → Parent PIN).

    var hasParentPIN: Bool { SalahController.shared.hasParentPIN }

    func checkParentPIN(_ pin: String) -> Bool { SalahController.shared.verifyParentPIN(pin) }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(round(ns.redComponent * 255)), Int(round(ns.greenComponent * 255)),
                      Int(round(ns.blueComponent * 255)))
    }
}
