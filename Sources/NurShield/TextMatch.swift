import Foundation

/// Whole-word / whole-phrase matching that treats letters and digits as word characters,
/// so "kill" does not match "skill" and "ham" does not match "hamburger".
struct PhraseMatcher: @unchecked Sendable {
    private let regex: NSRegularExpression?
    let phrases: [String]

    init(_ phrases: [String]) {
        self.phrases = phrases
        let sorted = phrases.map { $0.lowercased() }.sorted { $0.count > $1.count }
        let body = sorted.map { phrase -> String in
            // Escape, then let a single space also match "-", "_" or several spaces.
            NSRegularExpression.escapedPattern(for: phrase).replacingOccurrences(of: " ", with: "[\\s\\-_]+")
        }.joined(separator: "|")
        regex = body.isEmpty ? nil : try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:\(body))(?![\\p{L}\\p{N}])",
                                                              options: [.caseInsensitive])
    }

    /// All matches in `text` with their ranges, lowercased.
    func matches(in text: String) -> [(term: String, range: Range<String.Index>)] {
        guard let regex else { return [] }
        let ns = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: ns).compactMap { m in
            guard let r = Range(m.range, in: text) else { return nil }
            return (String(text[r]).lowercased(), r)
        }
    }

    func firstMatch(in text: String) -> String? {
        guard let regex else { return nil }
        let ns = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: ns), let r = Range(m.range, in: text) else { return nil }
        return String(text[r]).lowercased()
    }

    func contains(in text: String) -> Bool { firstMatch(in: text) != nil }
}

extension String {
    /// A short excerpt of the text around `range`, for showing evidence.
    func snippet(around range: Range<String.Index>, radius: Int = 60) -> String {
        let lower = index(range.lowerBound, offsetBy: -radius, limitedBy: startIndex) ?? startIndex
        let upper = index(range.upperBound, offsetBy: radius, limitedBy: endIndex) ?? endIndex
        var s = String(self[lower..<upper])
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if lower != startIndex { s = "…" + s }
        if upper != endIndex { s += "…" }
        return s
    }
}
