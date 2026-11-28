// Pure decisions of the screen shield: what gets covered, and how. Kept free of AppKit so tests can cover it.
import Foundation

enum CoverStyle: Equatable {
    case warn     // soft blur, "Sensitive news · tap to view"
    case block    // "Hidden by Nur", swallows clicks
}

/// What covers the browser's whole web area, if anything.
enum PageCover: Equatable {
    case none
    /// A site on the block list.
    case site(host: String, reason: String)
    /// A warned or blocked YouTube watch / Shorts page (or a warned tile the user tapped: `fromTile`).
    case video(id: String, title: String, reason: String, style: CoverStyle, fromTile: Bool)
}

enum ScreenShieldPolicy {
    /// How a classified video is covered. Kids mode turns a warning into a block; "Watch anyway" (`revealed`)
    /// only ever lifts a warning, never a block.
    static func style(for result: ClassifyResult?, kidsMode: Bool, revealed: Bool) -> CoverStyle? {
        guard let result else { return nil }
        switch result.level {
        case .allow: return nil
        case .block: return .block
        case .warn:
            if kidsMode || result.block { return .block }
            return revealed ? nil : .warn
        }
    }

    /// The cover for the whole page: a blocked site first, then a warned / blocked video page.
    static func pageCover(url: String?, settings: ShieldSettings, kidsMode: Bool,
                          watch: (id: String, title: String, result: ClassifyResult?)?, revealed: Bool) -> PageCover {
        guard settings.enabled, let url else { return .none }
        if let host = SiteBlocklist.host(of: url), SiteBlocklist.isAllowlisted(host: host, settings: settings) { return .none }
        if let reason = SiteBlocklist.blockReason(url: url, settings: settings), let host = SiteBlocklist.host(of: url) {
            return .site(host: host, reason: reason)
        }
        if let watch, let style = style(for: watch.result, kidsMode: kidsMode, revealed: revealed) {
            return .video(id: watch.id, title: watch.title, reason: watch.result?.reason ?? "Hidden by Nur", style: style, fromTile: false)
        }
        return .none
    }

    /// Whether the YouTube tiles of this page are filtered at all.
    static func filtersTiles(url: String?, settings: ShieldSettings) -> Bool {
        guard settings.enabled, let url, ScreenPage(url: url).isYouTube else { return false }
        if let host = SiteBlocklist.host(of: url), SiteBlocklist.isAllowlisted(host: host, settings: settings) { return false }
        return true
    }

    /// The modal's message for a video.
    static func message(style: CoverStyle, kidsMode: Bool, reason: String) -> String {
        if style == .warn { return "This news video may show violence or distressing scenes." }
        return kidsMode ? "Nur hid this video for you." : "Nur hid this video: \(reason)."
    }
}
