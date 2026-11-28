// Accessibility (AXUIElement) access to the frontmost browser. Everything here blocks on IPC with the browser,
// so it runs on ScreenShield's background queue, never the main thread.
import AppKit
import ApplicationServices
import CoreGraphics

enum BrowserKind: Equatable {
    case safari, chromium

    static let bundleIDs: [String: BrowserKind] = [
        "com.apple.Safari": .safari,
        "com.apple.SafariTechnologyPreview": .safari,
        "com.google.Chrome": .chromium,
        "com.google.Chrome.beta": .chromium,
        "com.google.Chrome.dev": .chromium,
        "com.google.Chrome.canary": .chromium,
        "com.google.chrome.for.testing": .chromium,
        "com.brave.Browser": .chromium,
        "com.brave.Browser.beta": .chromium,
        "company.thebrowser.Browser": .chromium,     // Arc
        "com.microsoft.edgemac": .chromium,
        "com.microsoft.edgemac.Beta": .chromium,
    ]

    static func of(bundleID: String?) -> BrowserKind? { bundleID.flatMap { bundleIDs[$0] } }
}

/// An AXUIElement as a `ScreenNode`. Its main attributes are fetched in one IPC round trip.
final class AXNode: ScreenNode {
    let element: AXUIElement
    private(set) var role = ""
    private(set) var title = ""
    private(set) var label = ""
    private(set) var url: String?
    private(set) var frame = CGRect.zero

    static let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute,
                             kAXDescriptionAttribute, "AXURL"] as CFArray

    init(_ element: AXUIElement) {
        self.element = element
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, Self.attributes, [], &values) == .success,
              let arr = values as? [AnyObject], arr.count == 6 else { return }
        role = arr[0] as? String ?? ""
        var p = CGPoint.zero, s = CGSize.zero
        if CFGetTypeID(arr[1]) == AXValueGetTypeID() { AXValueGetValue(arr[1] as! AXValue, .cgPoint, &p) }
        if CFGetTypeID(arr[2]) == AXValueGetTypeID() { AXValueGetValue(arr[2] as! AXValue, .cgSize, &s) }
        frame = CGRect(origin: p, size: s)
        title = arr[3] as? String ?? ""
        label = arr[4] as? String ?? ""
        if let u = arr[5] as? URL { url = u.absoluteString } else if let u = arr[5] as? String { url = u }
    }

    var children: [ScreenNode] { AX.children(element).map(AXNode.init) }
}

enum AX {
    static func value(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }

    static func element(_ e: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = value(e, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func children(_ e: AXUIElement) -> [AXUIElement] {
        (value(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    static func bool(_ e: AXUIElement, _ attr: String) -> Bool { (value(e, attr) as? Bool) ?? false }

    /// Position + size in one call; nil if the element is gone.
    static func frame(_ e: AXUIElement) -> CGRect? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, [kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &values) == .success,
              let arr = values as? [AnyObject], arr.count == 2,
              CFGetTypeID(arr[0]) == AXValueGetTypeID(), CFGetTypeID(arr[1]) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(arr[0] as! AXValue, .cgPoint, &p)
        AXValueGetValue(arr[1] as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    /// Asks a Chromium browser to build its web accessibility tree (Chrome only does this for assistive apps).
    static func enableChromiumAccessibility(_ app: AXUIElement, enhanced: Bool) {
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
    }

    /// Breadth-first search for the active tab's AXWebArea, not descending into toolbars or other web areas.
    static func findWebArea(in window: AXUIElement, maxDepth: Int = 14) -> (webArea: AXUIElement, viewport: CGRect)? {
        var level: [(AXUIElement, AXUIElement?)] = [(window, nil)]
        let skip: Set<String> = ["AXToolbar", "AXMenuBar", "AXMenu", "AXButton", "AXTextField", "AXStaticText",
                                 "AXPopUpButton", "AXImage", "AXSplitter", "AXRadioButton", "AXCheckBox"]
        for _ in 0..<maxDepth {
            var next: [(AXUIElement, AXUIElement?)] = []
            for (e, parent) in level {
                let role = (value(e, kAXRoleAttribute) as? String) ?? ""
                if role == "AXWebArea" {
                    guard let f = frame(e), f.width > 20, f.height > 20 else { continue }
                    // Safari: the scroll area around the web area is the viewport; Chromium reports the viewport itself.
                    var viewport = f
                    if let parent, (value(parent, kAXRoleAttribute) as? String) == "AXScrollArea", let pf = frame(parent) { viewport = pf }
                    return (e, viewport)
                }
                if skip.contains(role) { continue }
                for c in children(e) { next.append((c, e)) }
            }
            if next.isEmpty { break }
            level = next
        }
        return nil
    }

    static func press(_ e: AXUIElement) { AXUIElementPerformAction(e, kAXPressAction as CFString) }

    /// The readable text of the focused window's page (static text, headings, links), in reading order.
    /// Used by the halal radar to see what the restaurant page says (tags like "Halal", menu items).
    static func pageText(app: AXUIElement, maxChars: Int, maxNodes: Int = 6000) -> String? {
        guard let win = element(app, kAXFocusedWindowAttribute), let (web, _) = findWebArea(in: win) else { return nil }
        var out: [String] = []
        var chars = 0, nodes = 0
        var seen = Set<String>()
        func walk(_ e: AXUIElement, depth: Int) {
            guard nodes < maxNodes, chars < maxChars, depth < 60 else { return }
            nodes += 1
            var values: CFArray?
            let attrs = [kAXRoleAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] as CFArray
            guard AXUIElementCopyMultipleAttributeValues(e, attrs, [], &values) == .success,
                  let arr = values as? [AnyObject], arr.count == 4 else { return }
            let role = arr[0] as? String ?? ""
            var text: String?
            switch role {
            case "AXStaticText": text = arr[1] as? String
            case "AXHeading", "AXLink", "AXButton", "AXImage": text = (arr[2] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? arr[3] as? String
            default: break
            }
            if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count < 600, seen.insert(t).inserted {
                out.append(t); chars += t.count + 1
            }
            if role == "AXStaticText" { return }
            for c in children(e) { walk(c, depth: depth + 1) }
        }
        walk(web, depth: 0)
        let s = out.joined(separator: "\n")
        return s.isEmpty ? nil : String(s.prefix(maxChars))
    }

    /// Sends a key to one process (keeps working while a Nur panel has the keyboard).
    static func sendKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], to pid: pid_t) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let ev = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down) else { continue }
            ev.flags = flags
            ev.postToPid(pid)
        }
    }

    static let keyK: CGKeyCode = 40
    static let keyLeftBracket: CGKeyCode = 33
}

/// The CGWindow number of an app's window with this frame (for ordering Nur's overlays just above it).
enum WindowServer {
    static func windowNumber(pid: pid_t, frame: CGRect) -> Int? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        var best: (Int, CGFloat)?
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            let d = abs(r.minX - frame.minX) + abs(r.minY - frame.minY) + abs(r.width - frame.width) + abs(r.height - frame.height)
            if best == nil || d < best!.1 { best = (num, d) }
        }
        guard let best, best.1 < 40 else { return nil }
        return best.0
    }
}
