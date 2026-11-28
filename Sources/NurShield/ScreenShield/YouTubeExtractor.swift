// Pure logic of the screen shield: what page the browser shows, which YouTube videos are on screen and where
// their tiles are. Works on any `ScreenNode` tree, so tests drive it with a fake tree and the app with AX.
import CoreGraphics
import Foundation

/// One element of the browser's accessibility tree, as much of it as the shield needs.
protocol ScreenNode: AnyObject {
    var role: String { get }
    var title: String { get }
    var label: String { get }        // AXDescription
    var url: String? { get }
    /// Global screen coordinates, top-left origin (the AX convention).
    var frame: CGRect { get }
    var children: [ScreenNode] { get }
}

/// What kind of page the browser shows.
enum ScreenPage: Equatable {
    case youtubeFeed                 // home, search results, channel pages …
    case youtubeWatch(id: String)
    case youtubeShorts(id: String)
    case other

    init(url: String?) {
        guard let url, let c = URLComponents(string: url), let host = c.host?.lowercased(),
              host == "youtube.com" || host.hasSuffix(".youtube.com") else { self = .other; return }
        let path = c.path
        if path == "/watch", let v = c.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
            self = .youtubeWatch(id: v)
        } else if path.hasPrefix("/shorts/") {
            let id = String(path.dropFirst("/shorts/".count).prefix { $0 != "/" })
            self = id.isEmpty ? .youtubeFeed : .youtubeShorts(id: id)
        } else {
            self = .youtubeFeed
        }
    }

    var isYouTube: Bool { self != .other }
    var location: String {
        switch self {
        case .youtubeWatch: return "watch"
        case .youtubeShorts: return "shorts"
        case .youtubeFeed: return "feed"
        case .other: return "site"
        }
    }
}

/// How a video tile is laid out around its title link (YouTube does not expose thumbnails to accessibility,
/// so the tile is inferred from the title).
enum TileLayout: Equatable {
    case grid       // thumbnail above the title (home, shelves): channel avatar left of the title
    case list       // thumbnail left of the title (search results)
    case sidebar    // small thumbnail left of the title (watch page "up next")
    case short      // tall 9:16 thumbnail above the title
}

/// One video on screen.
struct ScreenVideo {
    /// The tile's key: the video id, plus "#n" when the same video has a second tile on screen.
    var id: String
    /// The YouTube video id (or "list:<id>" for a playlist).
    var videoID: String { String(id.split(separator: "#").first ?? Substring(id)) }
    var title: String
    var channel: String?
    var titleFrame: CGRect
    var tile: CGRect
    var layout: TileLayout
    /// The element followed while scrolling: the tile container when the browser exposes one, else the title link.
    var anchorFrame: CGRect = .zero
    var anchorIsTile = false
    /// `tile` relative to the anchor's origin, so the tile can follow it while scrolling.
    var tileOffset: CGRect { tile.offsetBy(dx: -anchorFrame.minX, dy: -anchorFrame.minY) }

    /// Where the tile is once the anchor has moved to `anchor` (nil when it scrolled out of view).
    func tile(followingAnchorAt anchor: CGRect) -> CGRect? {
        guard anchor.width > 0, anchor.height > 0 else { return nil }
        return anchorIsTile ? anchor.insetBy(dx: -4, dy: -4) : ScreenGeometry.follow(tileOffset: tileOffset, title: anchor)
    }
}

/// A link found while walking the tree.
struct ScreenLink {
    var url: String
    var text: String
    var frame: CGRect
    var node: ScreenNode?
}

/// The useful parts of one walk of the web area.
struct ScreenScan {
    var links: [ScreenLink] = []
    /// The player's play / pause button ("Pause (k)" / "Play (k)").
    var playPause: ScreenNode?
    var playPauseTitle: String = ""
    /// Video id -> the visible frame of the group that holds only that video's tile.
    var containers: [String: (frame: CGRect, node: ScreenNode)] = [:]
    var nodes = 0
}

enum YouTubeExtractor {
    /// Roles whose children the walk never needs.
    static let leafRoles: Set<String> = ["AXStaticText", "AXImage", "AXLink", "AXButton", "AXTextField", "AXTextArea",
                                         "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXSlider",
                                         "AXComboBox", "AXProgressIndicator"]

    /// Walks the web area, skipping subtrees entirely outside `visible` (grown by `margin` so tiles that are about to
    /// scroll in are known early). Stops after `maxNodes`. Also records, per video, the outermost tile-sized group
    /// that holds only that video (Chromium exposes YouTube's tile containers; Safari's tree is flat).
    static func scan(_ root: ScreenNode, visible: CGRect, margin: CGFloat = 220, maxNodes: Int = 5000) -> ScreenScan {
        var out = ScreenScan()
        let area = visible.insetBy(dx: -margin, dy: -margin)

        /// Returns the video ids under `node` (nil = more than one, so no container above can be a single tile).
        func visit(_ node: ScreenNode, isRoot: Bool) -> Set<String>? {
            out.nodes += 1
            if out.nodes > maxNodes { return [] }
            let f = node.frame
            let role = node.role
            // Zero-size groups can still hold visible children, so only non-empty frames are pruned.
            if !isRoot, !f.isEmpty, !f.intersects(area) { return [] }
            switch role {
            case "AXLink":
                guard let u = node.url, !u.isEmpty else { return [] }
                let text = node.title.isEmpty ? node.label : node.title
                out.links.append(ScreenLink(url: u, text: text, frame: f, node: node))
                if let v = videoID(u) { return [v.id] }
                return []
            case "AXButton":
                let t = node.title.isEmpty ? node.label : node.title
                if out.playPause == nil, isPlayPause(t) {
                    out.playPause = node; out.playPauseTitle = t
                }
                return []
            default:
                if leafRoles.contains(role) { return [] }
            }
            var ids: Set<String>? = []
            for child in node.children {
                let c = visit(child, isRoot: false)
                if let c, ids != nil { ids!.formUnion(c) } else { ids = nil }
                if let i = ids, i.count > 1 { ids = nil }
            }
            if !isRoot, let ids, ids.count == 1, let id = ids.first, !f.isEmpty, f.width <= 1400, f.height <= 720 {
                // Children come first, so a later (outer) group replaces an inner one.
                out.containers[id] = (f, node)
            }
            return ids
        }
        _ = visit(root, isRoot: true)
        return out
    }

    /// YouTube's player button: "Pause (k)" / "Play (k)" (Safari) or "Pause keyboard shortcut k" (Chrome).
    static func isPlayPause(_ t: String) -> Bool {
        (t.hasPrefix("Pause") || t.hasPrefix("Play")) && (t.hasSuffix("(k)") || t.hasSuffix("shortcut k"))
    }

    /// The video id a link points to, and whether it is a Short.
    static func videoID(_ url: String) -> (id: String, short: Bool)? {
        guard let c = URLComponents(string: url) else { return nil }
        if let h = c.host?.lowercased(), !(h == "youtube.com" || h.hasSuffix(".youtube.com")) { return nil }
        if c.path == "/watch", let v = c.queryItems?.first(where: { $0.name == "v" })?.value, v.count >= 6 { return (v, false) }
        if c.path.hasPrefix("/shorts/") {
            let id = String(c.path.dropFirst(8).prefix { $0 != "/" })
            if id.count >= 6 { return (id, true) }
        }
        // Playlists are tiles too ("list:" keeps their ids apart from video ids).
        if c.path == "/playlist", let l = c.queryItems?.first(where: { $0.name == "list" })?.value, l.count >= 6 { return ("list:" + l, false) }
        return nil
    }

    static func isChannelLink(_ url: String) -> Bool {
        guard let c = URLComponents(string: url) else { return false }
        if let h = c.host?.lowercased(), !(h == "youtube.com" || h.hasSuffix(".youtube.com")) { return false }
        return c.path.hasPrefix("/@") || c.path.hasPrefix("/channel/") || c.path.hasPrefix("/c/") || c.path.hasPrefix("/user/")
    }

    private static let durationSuffix = try! NSRegularExpression(
        pattern: "(\\s+(\\d+ (hours?|minutes?|seconds?),?))+\\s*$", options: [.caseInsensitive])
    private static let viewsSuffix = try! NSRegularExpression(
        pattern: "\\s+by\\s+.+?\\s+[\\d.,]+[KMB]?\\s+views?\\b.*$", options: [.caseInsensitive])

    /// "Kuwait drone strike kills two | BBC News 10 minutes, 39 seconds" -> "Kuwait drone strike kills two | BBC News".
    static func cleanTitle(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        for re in [viewsSuffix, durationSuffix] {
            s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "(558) BBC News war - YouTube" -> "BBC News war".
    static func cleanPageTitle(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("("), let close = s.firstIndex(of: ")"), s[s.index(after: s.startIndex)..<close].allSatisfy(\.isNumber) {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        for suffix in [" - YouTube", " – YouTube"] where s.hasSuffix(suffix) { s.removeLast(suffix.count) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func channelName(_ link: ScreenLink) -> String? {
        var t = link.text.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) ?? ""
        if t.hasPrefix("Go to channel ") { t.removeFirst("Go to channel ".count) }
        return t.isEmpty ? nil : t
    }

    /// The videos visible in `viewport`, with their tiles. `guideRight` is the right edge of YouTube's left
    /// navigation ("Home" link), used to find where list thumbnails start.
    static func videos(in scan: ScreenScan, page: ScreenPage, viewport: CGRect) -> [ScreenVideo] {
        let channels = scan.links.filter { isChannelLink($0.url) && !$0.frame.isEmpty }
        let home = scan.links.first { l in
            guard let c = URLComponents(string: l.url) else { return false }
            return c.path == "/" && (l.text == "Home" || l.text.isEmpty) && l.frame.width > 0 && l.frame.width < 260
        }
        let columnLeft = home.map { $0.frame.maxX + 24 } ?? (viewport.minX + 96)

        // One entry per tile. Links to the same video close together are one tile (keep the longest text); far apart
        // they are different tiles (a playlist's title and its first video both link to that video).
        var best: [String: (link: ScreenLink, short: Bool, videoID: String)] = [:]
        var order: [String] = []
        for l in scan.links {
            guard let (id, short) = videoID(l.url) else { continue }
            if case .youtubeWatch(let current) = page, current == id { continue }
            if case .youtubeShorts(let current) = page, current == id { continue }
            let text = cleanTitle(l.text)
            let hasContainer = scan.containers[id].map { !$0.frame.isEmpty } ?? false
            guard !text.isEmpty, (l.frame.width > 0 && l.frame.height > 0) || hasContainer else { continue }
            let near = order.first { key in
                guard let e = best[key], e.videoID == id else { return false }
                return abs(e.link.frame.midY - l.frame.midY) < 40 || l.frame.isEmpty || e.link.frame.isEmpty
            }
            if let near, let prev = best[near] {
                if text.count > cleanTitle(prev.link.text).count { best[near] = (l, short, id) }
            } else {
                let key = best[id] == nil ? id : "\(id)#\(order.count)"
                best[key] = (l, short, id); order.append(key)
            }
        }

        return order.compactMap { key in
            guard let (link, short, id) = best[key] else { return nil }
            let t = link.frame
            let layout: TileLayout
            let avatar = channels.first { c in
                abs(c.frame.minY - t.minY) < 12 && c.frame.maxX <= t.minX + 2 && t.minX - c.frame.maxX < 24 && c.frame.width < 60
            }
            if short { layout = .short }
            else if avatar != nil { layout = .grid }
            else if case .youtubeWatch = page, t.minX > viewport.midX - 40 { layout = .sidebar }
            else if t.minX - columnLeft > 200 { layout = .list }
            else { layout = .grid }

            var tile = tileRect(title: t, layout: layout, avatar: avatar?.frame, columnLeft: columnLeft)
            var anchor = t
            var anchorIsTile = false
            if key == id, let box = scan.containers[id]?.frame, isTileContainer(box, title: t) {
                // The real tile container (Chromium), already clipped to the viewport: track it directly.
                tile = box.insetBy(dx: -4, dy: -4)
                anchor = box; anchorIsTile = true
            }
            // The channel: a channel link inside the tile, preferring the text link over the avatar.
            let inTile = channels.filter { tile.insetBy(dx: -8, dy: -8).intersects($0.frame) }
            let channel = (inTile.first { !$0.text.hasPrefix("Go to channel") } ?? inTile.first).flatMap(channelName)
            return ScreenVideo(id: key, title: cleanTitle(link.text), channel: channel, titleFrame: t, tile: tile, layout: layout,
                               anchorFrame: anchor, anchorIsTile: anchorIsTile)
        }
    }

    /// A group only counts as the tile when it is clearly more than the title (a heading around the title link is not),
    /// or when the title itself is scrolled out and only the group's visible part is known.
    static func isTileContainer(_ box: CGRect, title t: CGRect) -> Bool {
        guard !box.isEmpty else { return false }
        if t.isEmpty { return true }
        return box.height >= t.height + 40 && box.width >= t.width - 2
    }

    /// The whole tile (thumbnail + title + channel line), inferred from the title link.
    static func tileRect(title t: CGRect, layout: TileLayout, avatar: CGRect?, columnLeft: CGFloat) -> CGRect {
        switch layout {
        case .grid:
            let left = avatar?.minX ?? t.minX
            let width = max(t.maxX - left + 28, 200)
            let thumbH = width * 9 / 16
            return CGRect(x: left - 4, y: t.minY - 12 - thumbH - 4, width: width + 8, height: thumbH + 16 + t.height + 64)
        case .list:
            let thumbW = min(500, max(240, t.minX - 16 - columnLeft))
            let thumbH = thumbW * 9 / 16
            let left = t.minX - 16 - thumbW
            return CGRect(x: left - 4, y: t.minY - 4, width: t.maxX - left + 48, height: max(thumbH, t.height + 80) + 8)
        case .sidebar:
            let left = t.minX - 8 - 168
            return CGRect(x: left - 4, y: t.minY - 4, width: t.maxX - left + 36, height: max(94, t.height + 40) + 8)
        case .short:
            let thumbH = t.width * 16 / 9
            return CGRect(x: t.minX - 4, y: t.minY - 8 - thumbH - 4, width: t.width + 8, height: thumbH + 12 + t.height + 30)
        }
    }

    /// The channel of the video being watched: the first channel link just below the title heading.
    static func watchChannel(in scan: ScreenScan, viewport: CGRect) -> String? {
        let candidates = scan.links.filter { isChannelLink($0.url) && !$0.frame.isEmpty && $0.frame.minX < viewport.midX + 200 }
        return candidates.first { !$0.text.hasPrefix("Go to channel") && !$0.text.isEmpty }.flatMap(channelName)
            ?? candidates.first.flatMap(channelName)
    }
}

enum ScreenGeometry {
    /// The part of `rect` inside `bounds`, or nil when less than `minSide` points of it would show.
    static func clip(_ rect: CGRect, to bounds: CGRect, minSide: CGFloat = 6) -> CGRect? {
        let r = rect.intersection(bounds)
        guard !r.isNull, r.width >= minSide, r.height >= minSide else { return nil }
        return r
    }

    /// AX (top-left origin, y down) -> Cocoa (bottom-left origin of the primary screen, y up).
    static func toCocoa(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Moves a tile so it keeps its place relative to a title that has moved (scrolling).
    static func follow(tileOffset: CGRect, title: CGRect) -> CGRect {
        tileOffset.offsetBy(dx: title.minX, dy: title.minY)
    }

    /// YouTube's sticky header (search box) height: tiles scrolled under it are clipped so the search box stays usable.
    static let youtubeMasthead: CGFloat = 56

    /// The area tile covers may use: the viewport, minus YouTube's header.
    static func tileClip(viewport: CGRect, page: ScreenPage) -> CGRect {
        guard page.isYouTube, viewport.height > youtubeMasthead * 2 else { return viewport }
        return CGRect(x: viewport.minX, y: viewport.minY + youtubeMasthead, width: viewport.width, height: viewport.height - youtubeMasthead)
    }

    /// True when the window is on some screen enough to matter.
    static func isOnScreen(_ window: CGRect, screens: [CGRect]) -> Bool {
        screens.contains { s in
            let i = s.intersection(window)
            return !i.isNull && i.width >= 40 && i.height >= 40
        }
    }
}
