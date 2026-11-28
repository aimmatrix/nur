// Agent tools exposed by NurShield. NurApp registers them via ShieldController.shared.tools.
import Foundation
import NurCore

private func decodeInput<T: Decodable>(_ type: T.Type, _ json: String) -> T? {
    let data = Data((json.isEmpty ? "{}" : json).utf8)
    return try? JSONDecoder().decode(T.self, from: data)
}

private func encodeOutput<T: Encodable>(_ value: T) -> String {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    enc.dateEncodingStrategy = .iso8601
    return (try? enc.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
}

struct CheckRestaurantHalalTool: NurAgentTool {
    let name = "check_restaurant_halal"
    let description = """
    Checks whether a restaurant is halal using OpenStreetMap and the restaurant's own website. Returns a verdict \
    (certified / claimsHalal / notHalal / unknown) with evidence links and questions to ask. A card is shown to \
    the user automatically. It is a confidence verdict, not a fatwa.
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"query":{"type":"string","description":"Restaurant name plus area or postcode, e.g. 'Tayyabs, Whitechapel'"},"latitude":{"type":"number"},"longitude":{"type":"number"}},"required":["query"]}
    """

    func run(inputJSON: String) async throws -> String {
        struct In: Decodable { var query: String?; var latitude: Double?; var longitude: Double? }
        let input = decodeInput(In.self, inputJSON)
        let verdict = await HalalChecker.shared.check(input?.query ?? "", latitude: input?.latitude, longitude: input?.longitude)
        await MainActor.run {
            NurCardSink.shared.post(.halal(verdict))
            let mood: NurMood
            switch verdict.level {
            case .certified: mood = .halal
            case .notHalal: mood = .notHalal
            case .claimsHalal, .unknown: mood = .unsure
            }
            NurBus.shared.flash(mood, seconds: 3)
        }
        return encodeOutput(verdict)
    }
}

struct CheckIngredientsTool: NurAgentTool {
    let name = "check_ingredients"
    let description = """
    Checks an ingredients list (text) against a bundled list of E-numbers and ingredients, marking each as haram, \
    doubtful (mushbooh) or halal with a short note. Use it for food labels the user pastes.
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"text":{"type":"string","description":"The ingredients text, e.g. 'Sugar, glucose syrup, gelatine, E120, E471'"}},"required":["text"]}
    """

    func run(inputJSON: String) async throws -> String {
        struct In: Decodable { var text: String? }
        let text = decodeInput(In.self, inputJSON)?.text ?? inputJSON
        let report = IngredientDatabase.lookup(text)
        await MainActor.run {
            switch report.overall {
            case .haram: NurBus.shared.flash(.notHalal, seconds: 2.5)
            case .doubtful, .nothingRecognised: NurBus.shared.flash(.unsure, seconds: 2.5)
            case .noConcernsFound: NurBus.shared.flash(.halal, seconds: 2.5)
            }
        }
        return encodeOutput(report)
    }
}

struct ShieldStatusTool: NurAgentTool {
    let name = "shield_status"
    let description = "Reports the content shield: on/off, kids mode, which categories are hidden, whether the browser extension is connected, and recent blocks."
    let inputSchemaJSON = #"{"type":"object","properties":{}}"#

    func run(inputJSON: String) async throws -> String {
        struct Recent: Encodable { var date: Date; var type: String; var title: String?; var url: String?; var reason: String }
        struct Out: Encodable {
            var enabled: Bool; var kidsMode: Bool; var categories: [String]; var bridge: String
            var extensionConnected: Bool; var extensionLastSeen: Date?; var customBlockedDomains: [String]
            var blocksToday: Int; var recent: [Recent]
        }
        let out: Out = await MainActor.run {
            let c = ShieldController.shared
            let connected = c.extensionLastSeen.map { Date().timeIntervalSince($0) < 180 } ?? false
            return Out(enabled: c.settings.enabled, kidsMode: c.kidsMode,
                       categories: c.settings.categories.sorted().map(\.label), bridge: c.bridgeStatus.text,
                       extensionConnected: connected, extensionLastSeen: c.extensionLastSeen,
                       customBlockedDomains: c.settings.blockedDomains, blocksToday: c.blocksToday,
                       recent: c.log.prefix(5).map { Recent(date: $0.date, type: $0.kind.rawValue, title: $0.title, url: $0.url, reason: $0.reason) })
        }
        return encodeOutput(out)
    }
}

struct ShieldBlockDomainTool: NurAgentTool {
    let name = "shield_block_domain"
    let description = "Adds a website to the shield's block list (the browser extension picks it up within a minute). Set block=false to remove it again."
    let inputSchemaJSON = """
    {"type":"object","properties":{"domain":{"type":"string","description":"e.g. 'example.com' or a full URL"},"block":{"type":"boolean","default":true}},"required":["domain"]}
    """

    func run(inputJSON: String) async throws -> String {
        struct In: Decodable { var domain: String?; var block: Bool? }
        let input = decodeInput(In.self, inputJSON)
        let raw = input?.domain ?? ""
        let block = input?.block ?? true
        return await MainActor.run {
            let c = ShieldController.shared
            guard let d = ShieldDomain.normalize(raw) else {
                return encodeOutput(["ok": "false", "error": "\"\(raw)\" doesn't look like a website address."])
            }
            if block { c.blockDomain(d) } else { c.removeBlocked(d) }
            return encodeOutput(["ok": "true", "domain": d, "blocked": block ? "true" : "false",
                                 "blockedDomains": c.settings.blockedDomains.joined(separator: ", ")])
        }
    }
}
