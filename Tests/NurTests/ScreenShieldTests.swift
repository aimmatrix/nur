import CoreGraphics
import XCTest
import NurCore
@testable import NurShield

/// A made-up accessibility tree for the extractor.
final class FakeNode: ScreenNode {
    let role: String
    let title: String
    let label: String
    let url: String?
    let frame: CGRect
    let children: [ScreenNode]
    init(_ role: String, _ frame: CGRect, title: String = "", label: String = "", url: String? = nil, _ children: [ScreenNode] = []) {
        self.role = role; self.frame = frame; self.title = title; self.label = label; self.url = url; self.children = children
    }
}

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }

final class ScreenShieldSiteTests: XCTestCase {
    func testHostParsing() {
        XCTAssertEqual(SiteBlocklist.host(of: "https://www.Bet365.com/#/HO/"), "bet365.com")
        XCTAssertEqual(SiteBlocklist.host(of: "http://sports.bet365.com"), "sports.bet365.com")
        XCTAssertNil(SiteBlocklist.host(of: "about:blank"))
        XCTAssertNil(SiteBlocklist.host(of: "file:///tmp/x.html"))
    }

    func testDefaultBlocklistAndCategories() {
        var s = ShieldSettings()
        XCTAssertEqual(SiteBlocklist.blockReason(url: "https://www.bet365.com/", settings: s), "Gambling")
        XCTAssertEqual(SiteBlocklist.blockReason(url: "https://sports.williamhill.com/betting", settings: s), "Gambling")
        XCTAssertEqual(SiteBlocklist.blockReason(url: "https://tinder.com", settings: s), "Dating / romance")
        XCTAssertNotNil(SiteBlocklist.blockReason(url: "https://example-casino-site.net", settings: s), "host keyword")
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://www.youtube.com/", settings: s))
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://betterhelp.com", settings: s), "'bet' alone is not a keyword")
        // A category switched off turns its list off.
        s.categories.remove(.gambling)
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://www.bet365.com/", settings: s))
        // The shield switched off blocks nothing.
        s = ShieldSettings(); s.enabled = false
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://www.bet365.com/", settings: s))
    }

    func testCustomBlockAndAllowlistWins() {
        var s = ShieldSettings()
        s.blockedDomains = ["example.com"]
        XCTAssertEqual(SiteBlocklist.blockReason(url: "https://news.example.com/a", settings: s), "On your family block list")
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://notexample.com", settings: s))
        s.allowedDomains = ["bet365.com", "example.com"]
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://www.bet365.com/", settings: s))
        XCTAssertNil(SiteBlocklist.blockReason(url: "https://example.com", settings: s))
        XCTAssertEqual(ScreenShieldPolicy.pageCover(url: "https://bet365.com", settings: s, kidsMode: true, watch: nil, revealed: false), .none)
    }

    /// The Swift lists must equal DEFAULT_BLOCKLIST / HOST_KEYWORDS in extension/rules.js.
    func testListsMatchExtension() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("extension/rules.js")
        let js = try String(contentsOf: url, encoding: .utf8)
        func block(_ name: String) throws -> String {
            let start = try XCTUnwrap(js.range(of: "export const \(name) = {"))
            let end = try XCTUnwrap(js.range(of: "};", range: start.upperBound..<js.endIndex))
            return String(js[start.upperBound..<end.lowerBound])
        }
        func lists(_ body: String) -> [String: [String]] {
            var out: [String: [String]] = [:]
            let re = try! NSRegularExpression(pattern: "(\\w+):\\s*\\[([^\\]]*)\\]")
            for m in re.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                let key = String(body[Range(m.range(at: 1), in: body)!])
                let items = String(body[Range(m.range(at: 2), in: body)!])
                out[key] = items.components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \n'")) }.filter { !$0.isEmpty }
            }
            return out
        }
        let jsBlock = lists(try block("DEFAULT_BLOCKLIST"))
        let jsHost = lists(try block("HOST_KEYWORDS"))
        XCTAssertEqual(Set(jsBlock.keys), Set(SiteBlocklist.defaultBlocklist.keys.map(\.rawValue)))
        for (c, l) in SiteBlocklist.defaultBlocklist { XCTAssertEqual(jsBlock[c.rawValue], l, "DEFAULT_BLOCKLIST.\(c.rawValue)") }
        for (c, l) in SiteBlocklist.hostKeywords { XCTAssertEqual(jsHost[c.rawValue], l, "HOST_KEYWORDS.\(c.rawValue)") }
    }

    func testPageKinds() {
        XCTAssertEqual(ScreenPage(url: "https://www.youtube.com/watch?v=abc123XYZ00&t=3"), .youtubeWatch(id: "abc123XYZ00"))
        XCTAssertEqual(ScreenPage(url: "https://m.youtube.com/shorts/Zx9yAbCdEfG"), .youtubeShorts(id: "Zx9yAbCdEfG"))
        XCTAssertEqual(ScreenPage(url: "https://www.youtube.com/results?search_query=x"), .youtubeFeed)
        XCTAssertEqual(ScreenPage(url: "https://notyoutube.com/watch?v=x"), .other)
        XCTAssertEqual(ScreenPage(url: nil), .other)
    }
}

final class ScreenShieldPolicyTests: XCTestCase {
    private let warn = ClassifyResult(id: "n", level: .warn, reason: ShieldRules.newsReason, category: "news")
    private let block = ClassifyResult(id: "g", level: .block, reason: "Gambling (\"casino\")", category: "gambling")

    func testStyles() {
        XCTAssertNil(ScreenShieldPolicy.style(for: nil, kidsMode: false, revealed: false))
        XCTAssertNil(ScreenShieldPolicy.style(for: ClassifyResult(id: "a", level: .allow), kidsMode: true, revealed: false))
        XCTAssertEqual(ScreenShieldPolicy.style(for: warn, kidsMode: false, revealed: false), .warn)
        XCTAssertNil(ScreenShieldPolicy.style(for: warn, kidsMode: false, revealed: true), "Watch anyway lifts a warning")
        XCTAssertEqual(ScreenShieldPolicy.style(for: block, kidsMode: false, revealed: true), .block, "but never a block")
    }

    func testKidsModeTurnsWarningsIntoBlocks() {
        XCTAssertEqual(ScreenShieldPolicy.style(for: warn, kidsMode: true, revealed: false), .block)
        XCTAssertEqual(ScreenShieldPolicy.style(for: warn, kidsMode: true, revealed: true), .block, "no Watch anyway in kids mode")
        // The classifier's kids-mode result (block: true, level: warn) also reads as a block.
        XCTAssertEqual(ScreenShieldPolicy.style(for: warn.applying(kidsMode: true), kidsMode: false, revealed: true), .block)
        let cover = ScreenShieldPolicy.pageCover(url: "https://www.youtube.com/watch?v=n", settings: ShieldSettings(), kidsMode: true,
                                                 watch: (id: "n", title: "Missile strike", result: warn), revealed: true)
        guard case .video(_, _, _, .block, false) = cover else { return XCTFail("kids: \(cover)") }
        XCTAssertEqual(ScreenShieldPolicy.message(style: .block, kidsMode: true, reason: "x"), "Nur hid this video for you.")
    }

    func testWatchPageCover() {
        let s = ShieldSettings()
        let url = "https://www.youtube.com/watch?v=n"
        guard case .video("n", "War report", _, .warn, false) = ScreenShieldPolicy.pageCover(
            url: url, settings: s, kidsMode: false, watch: (id: "n", title: "War report", result: warn), revealed: false) else {
            return XCTFail("warned watch page should be covered")
        }
        XCTAssertEqual(ScreenShieldPolicy.pageCover(url: url, settings: s, kidsMode: false,
                                                    watch: (id: "n", title: "War report", result: warn), revealed: true), .none)
        XCTAssertEqual(ScreenShieldPolicy.pageCover(url: url, settings: s, kidsMode: false,
                                                    watch: (id: "n", title: "War report", result: nil), revealed: false), .none,
                       "not classified yet")
        var off = s; off.enabled = false
        XCTAssertEqual(ScreenShieldPolicy.pageCover(url: url, settings: off, kidsMode: true,
                                                    watch: (id: "g", title: "Casino", result: block), revealed: false), .none)
        XCTAssertFalse(ScreenShieldPolicy.filtersTiles(url: url, settings: off))
        XCTAssertTrue(ScreenShieldPolicy.filtersTiles(url: url, settings: s))
        XCTAssertFalse(ScreenShieldPolicy.filtersTiles(url: "https://example.com", settings: s))
    }

    func testSiteBeatsVideo() {
        let c = ScreenShieldPolicy.pageCover(url: "https://www.bet365.com/", settings: ShieldSettings(), kidsMode: false, watch: nil, revealed: false)
        XCTAssertEqual(c, .site(host: "bet365.com", reason: "Gambling"))
    }

    /// Made-up titles only: explicit / gore detection is exercised here, never with real content.
    func testMadeUpTitlesThroughTheRules() {
        func level(_ t: String, _ ch: String? = nil) -> ShieldLevel { ShieldRules.judge(ClassifyItem(id: "x", title: t, channel: ch), categories: ShieldCategory.defaultOn).level }
        XCTAssertEqual(level("graphic uncensored fight footage compilation"), .block)
        XCTAssertEqual(level("Graphic Content [18+]"), .block)
        XCTAssertEqual(level("xxx nsfw clip"), .block)
        XCTAssertEqual(level("Missile strike kills 12", "Sky News"), .warn)
        XCTAssertEqual(level("Surah Al-Kahf recitation"), .allow)
    }
}

final class ScreenShieldExtractorTests: XCTestCase {
    func testCleanTitles() {
        XCTAssertEqual(YouTubeExtractor.cleanTitle("Kuwait drone strike kills two | BBC News 10 minutes, 39 seconds"), "Kuwait drone strike kills two | BBC News")
        XCTAssertEqual(YouTubeExtractor.cleanTitle("Some video by Some Channel 1.2M views 3 days ago 10 minutes"), "Some video")
        XCTAssertEqual(YouTubeExtractor.cleanPageTitle("(558) BBC News war - YouTube"), "BBC News war")
        XCTAssertEqual(YouTubeExtractor.cleanPageTitle("Surah Al-Kahf - YouTube"), "Surah Al-Kahf")
        XCTAssertTrue(YouTubeExtractor.isPlayPause("Pause (k)"))
        XCTAssertTrue(YouTubeExtractor.isPlayPause("Play keyboard shortcut k"))
        XCTAssertFalse(YouTubeExtractor.isPlayPause("Playlist"))
    }

    func testVideoIDs() {
        XCTAssertEqual(YouTubeExtractor.videoID("https://www.youtube.com/watch?v=MpEcr0JLRTU&pp=x")?.id, "MpEcr0JLRTU")
        XCTAssertEqual(YouTubeExtractor.videoID("https://www.youtube.com/shorts/AbCdEfGhIjK")?.short, true)
        XCTAssertEqual(YouTubeExtractor.videoID("https://www.youtube.com/playlist?list=PL123456")?.id, "list:PL123456")
        XCTAssertNil(YouTubeExtractor.videoID("https://www.youtube.com/@BBCNews"))
        XCTAssertNil(YouTubeExtractor.videoID("https://evil.com/watch?v=MpEcr0JLRTU"))
        XCTAssertTrue(YouTubeExtractor.isChannelLink("https://www.youtube.com/@BBCNews"))
    }

    /// Safari-style flat tree: a grid tile (avatar left of the title), a list row, an off-screen tile, a channel link.
    func testFlatTreeExtraction() {
        let viewport = r(100, 112, 1280, 828)
        let web = FakeNode("AXWebArea", r(100, 112, 1280, 7000), url: "https://www.youtube.com/results?search_query=x", [
            FakeNode("AXLink", r(104, 200, 64, 76), title: "Home", url: "https://www.youtube.com/"),
            // Grid tile: avatar, title, channel.
            FakeNode("AXLink", r(560, 790, 36, 36), title: "Go to channel BBC News", url: "https://www.youtube.com/@BBCNews"),
            FakeNode("AXHeading", r(604, 790, 292, 41), title: "Missile strike", [
                FakeNode("AXLink", r(604, 790, 292, 41), title: "Missile strike on city kills 12 | BBC News 15 minutes",
                         url: "https://www.youtube.com/watch?v=AAAAAAAAAAA", [FakeNode("AXStaticText", r(604, 792, 248, 37))]),
            ]),
            FakeNode("AXLink", r(604, 838, 57, 19), title: "BBC News", url: "https://www.youtube.com/@BBCNews"),
            // List row: title far right of the column.
            FakeNode("AXLink", r(712, 208, 596, 52), title: "Casino slots big win compilation 11 minutes",
                     url: "https://www.youtube.com/watch?v=BBBBBBBBBBB"),
            // Off screen (below the viewport): pruned.
            FakeNode("AXLink", r(712, 5000, 596, 27), title: "Far away video", url: "https://www.youtube.com/watch?v=CCCCCCCCCCC"),
            // Player button.
            FakeNode("AXButton", r(128, 627, 40, 40), title: "Pause (k)"),
        ])
        let scan = YouTubeExtractor.scan(web, visible: viewport)
        XCTAssertEqual(scan.playPauseTitle, "Pause (k)")
        XCTAssertFalse(scan.links.contains { $0.url.contains("CCCCCCCCCCC") }, "off-screen subtree pruned")
        let videos = YouTubeExtractor.videos(in: scan, page: .youtubeFeed, viewport: viewport)
        XCTAssertEqual(videos.map(\.id), ["AAAAAAAAAAA", "BBBBBBBBBBB"])

        let grid = videos[0]
        XCTAssertEqual(grid.layout, .grid)
        XCTAssertEqual(grid.title, "Missile strike on city kills 12 | BBC News")
        XCTAssertEqual(grid.channel, "BBC News")
        XCTAssertTrue(grid.tile.minY < 790 - 150, "grid thumbnail sits above the title")
        XCTAssertTrue(grid.tile.contains(r(560, 790, 36, 36)), "tile includes the avatar")

        let list = videos[1]
        XCTAssertEqual(list.layout, .list)
        XCTAssertEqual(list.title, "Casino slots big win compilation")
        XCTAssertTrue(list.tile.minX < 712 - 300, "list thumbnail sits left of the title")
        XCTAssertEqual(list.tile.minY, 204)
    }

    /// Chromium-style tree: real tile containers, including one whose title is scrolled out (clamped to 0 height).
    func testChromiumContainers() {
        let viewport = r(80, 176, 1280, 739)
        func tile(_ id: String, _ box: CGRect, _ title: CGRect, _ text: String) -> FakeNode {
            FakeNode("AXGroup", box, [
                FakeNode("AXGroup", r(box.minX, box.minY, box.width, 200)),
                FakeNode("AXHeading", title, [FakeNode("AXLink", title, title: text, url: "https://www.youtube.com/watch?v=\(id)")]),
            ])
        }
        let web = FakeNode("AXWebArea", viewport, url: "https://www.youtube.com/results?search_query=x", [
            FakeNode("AXGroup", r(176, 424, 1160, 491), [
                tile("DDDDDDDDDDD", r(176, 424, 360, 300), r(220, 640, 292, 41), "War report one"),
                tile("EEEEEEEEEEE", r(904, 797, 360, 118), r(948, 915, 292, 0), "War report two"),     // title clamped
                tile("FFFFFFFFFFF", r(540, 915, 360, 0), r(584, 915, 292, 0), "Entirely below"),        // nothing visible
            ]),
        ])
        let videos = YouTubeExtractor.videos(in: YouTubeExtractor.scan(web, visible: viewport), page: .youtubeFeed, viewport: viewport)
        XCTAssertEqual(videos.map(\.id), ["DDDDDDDDDDD", "EEEEEEEEEEE"])
        XCTAssertEqual(videos[0].tile, r(176, 424, 360, 300).insetBy(dx: -4, dy: -4))
        XCTAssertTrue(videos[0].anchorIsTile)
        XCTAssertEqual(videos[1].tile, r(904, 797, 360, 118).insetBy(dx: -4, dy: -4), "visible part of a tile whose title is below the fold")
        // Following the container while scrolling.
        XCTAssertEqual(videos[0].tile(followingAnchorAt: r(176, 300, 360, 300)), r(172, 296, 368, 308))
        XCTAssertNil(videos[0].tile(followingAnchorAt: r(176, 915, 360, 0)))
    }

    func testSameVideoTwiceFarApartIsTwoTiles() {
        let viewport = r(100, 112, 1280, 828)
        let web = FakeNode("AXWebArea", viewport, url: "https://www.youtube.com/results?search_query=x", [
            FakeNode("AXLink", r(712, 234, 574, 26), title: "Graphic Content [18+]", url: "https://www.youtube.com/watch?v=GGGGGGGGGGG&list=PL1"),
            FakeNode("AXLink", r(712, 308, 523, 14), title: "First video of the playlist", url: "https://www.youtube.com/watch?v=GGGGGGGGGGG&list=PL1"),
        ])
        let videos = YouTubeExtractor.videos(in: YouTubeExtractor.scan(web, visible: viewport), page: .youtubeFeed, viewport: viewport)
        XCTAssertEqual(videos.count, 2)
        XCTAssertEqual(videos.map(\.videoID), ["GGGGGGGGGGG", "GGGGGGGGGGG"])
        XCTAssertEqual(videos[0].title, "Graphic Content [18+]")
    }

    func testWatchPageSkipsCurrentVideoAndUsesSidebar() {
        let viewport = r(80, 176, 1280, 739)
        let web = FakeNode("AXWebArea", viewport, url: "https://www.youtube.com/watch?v=CURRENTVID1", [
            FakeNode("AXLink", r(96, 751, 880, 28), title: "Current video", url: "https://www.youtube.com/watch?v=CURRENTVID1"),
            FakeNode("AXLink", r(96, 787, 52, 43), title: "BBC News", url: "https://www.youtube.com/@BBCNews"),
            FakeNode("AXLink", r(1224, 300, 120, 60), title: "Up next", url: "https://www.youtube.com/watch?v=UPNEXTVID01"),
        ])
        let scan = YouTubeExtractor.scan(web, visible: viewport)
        let videos = YouTubeExtractor.videos(in: scan, page: .youtubeWatch(id: "CURRENTVID1"), viewport: viewport)
        XCTAssertEqual(videos.map(\.id), ["UPNEXTVID01"])
        XCTAssertEqual(videos[0].layout, .sidebar)
        XCTAssertEqual(videos[0].tile.minX, 1224 - 8 - 168 - 4)
        XCTAssertEqual(YouTubeExtractor.watchChannel(in: scan, viewport: viewport), "BBC News")
    }
}

final class ScreenShieldGeometryTests: XCTestCase {
    func testClip() {
        let vp = r(100, 100, 800, 600)
        XCTAssertEqual(ScreenGeometry.clip(r(50, 80, 200, 100), to: vp), r(100, 100, 150, 80))
        XCTAssertNil(ScreenGeometry.clip(r(0, 0, 50, 50), to: vp), "outside")
        XCTAssertNil(ScreenGeometry.clip(r(100, 697, 300, 100), to: vp), "only a 3pt sliver would show")
        XCTAssertEqual(ScreenGeometry.clip(r(200, 200, 10, 10), to: vp), r(200, 200, 10, 10))
    }

    func testCocoaFlip() {
        // Primary screen 982pt tall: an AX rect at the very top maps to the top of Cocoa space.
        XCTAssertEqual(ScreenGeometry.toCocoa(r(80, 0, 100, 50), primaryHeight: 982), r(80, 932, 100, 50))
        XCTAssertEqual(ScreenGeometry.toCocoa(r(80, 176, 1280, 739), primaryHeight: 982), r(80, 67, 1280, 739))
    }

    func testMastheadClipAndOnScreen() {
        let vp = r(80, 176, 1280, 739)
        XCTAssertEqual(ScreenGeometry.tileClip(viewport: vp, page: .youtubeFeed), r(80, 232, 1280, 683))
        XCTAssertEqual(ScreenGeometry.tileClip(viewport: vp, page: .other), vp)
        let screens = [r(0, 0, 1512, 982)]
        XCTAssertTrue(ScreenGeometry.isOnScreen(r(80, 33, 1280, 882), screens: screens))
        XCTAssertFalse(ScreenGeometry.isOnScreen(r(3000, 33, 1280, 882), screens: screens), "moved off-screen")
        XCTAssertEqual(ScreenGeometry.follow(tileOffset: r(-10, -200, 300, 320), title: r(500, 400, 292, 41)), r(490, 200, 300, 320))
    }
}
