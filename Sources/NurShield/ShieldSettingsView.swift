import AppKit
import SwiftUI
import NurCore

public struct ShieldSettingsView: View {
    @ObservedObject private var shield = ShieldController.shared
    @ObservedObject private var bus = NurBus.shared
    @ObservedObject private var screen = ScreenShield.shared
    @State private var showExtension = false
    @State private var newBlocked = ""
    @State private var newAllowed = ""
    @State private var newChannel = ""
    @State private var inputError: String?
    @State private var copied = false

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                screenCard
                card {
                    Toggle(isOn: Binding(get: { shield.settings.enabled }, set: { v in shield.update { $0.enabled = v } })) {
                        rowLabel("Content shield", "Hides videos and blocks sites in Safari, Chrome, Brave and Arc.", "shield.lefthalf.filled")
                    }
                    divider
                    // Kids mode has one owner: Settings → General (turning it off needs the parent PIN).
                    HStack {
                        rowLabel("Kids mode", "Turn on or off in Settings → General. Blocked pages say \"Ask a parent\" and hidden videos can't be revealed.", "figure.and.child.holdinghands")
                        Spacer()
                        Text(bus.kidsMode ? "On" : "Off")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(bus.kidsMode ? NurTheme.gold : NurTheme.muted)
                    }
                }
                .toggleStyle(.switch)
                .tint(NurTheme.gold)

                sectionTitle("Halal radar")
                HalalRadarSettings()

                sectionTitle("Hide on YouTube")
                card {
                    let cols = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
                    LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                        ForEach(ShieldCategory.allCases) { c in
                            Toggle(isOn: Binding(get: { shield.settings.categories.contains(c) }, set: { shield.setCategory(c, on: $0) })) {
                                Label(c.label, systemImage: c.symbol).font(.system(size: 12.5, design: .rounded)).foregroundStyle(NurTheme.cream)
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    Text("Music is off by default; it's a family choice. Nasheeds and Qur'an recitation are never hidden as music.")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
                }
                .disabled(!shield.settings.enabled)
                .opacity(shield.settings.enabled ? 1 : 0.5)

                sectionTitle("Websites")
                card {
                    domainEditor(title: "Always block", placeholder: "example.com", text: $newBlocked, items: shield.settings.blockedDomains,
                                 symbol: "nosign", add: { shield.blockDomain($0) }, remove: { shield.removeBlocked($0) })
                    divider
                    domainEditor(title: "Always allow", placeholder: "school.example.org", text: $newAllowed, items: shield.settings.allowedDomains,
                                 symbol: "checkmark.circle", add: { shield.allowDomain($0) }, remove: { shield.removeAllowed($0) })
                    divider
                    channelEditor
                    if let inputError {
                        Text(inputError).font(.system(size: 11, design: .rounded)).foregroundStyle(ShieldPalette.red)
                    }
                    Text("Adult and gambling sites are blocked by Nur's built-in list (dating sites too, when that category is on).")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
                }

                sectionTitle("What Nur blocked")
                blockLog

                DisclosureGroup(isExpanded: $showExtension) {
                    installCard.padding(.top, 6)
                } label: {
                    Text("OPTIONAL: CHROME EXTENSION").font(.system(size: 11, weight: .bold, design: .rounded)).tracking(0.8)
                        .foregroundStyle(NurTheme.muted)
                }
                .tint(NurTheme.gold)
            }
            .padding(18)
        }
        .background(ShieldPalette.bg)
        .frame(minWidth: 460, minHeight: 520)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 12) {
            NurCatProvider.shared.view(.covering, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text("Shield").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(NurTheme.cream)
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText).font(.system(size: 11.5, design: .rounded)).foregroundStyle(NurTheme.muted)
                }
            }
            Spacer()
            Button("Test block") { shield.simulateBlock() }
                .buttonStyle(.bordered)
                .help("Nur acts as if a video was just hidden")
        }
    }

    private var screenCard: some View {
        card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "macwindow.on.rectangle").font(.system(size: 16)).foregroundStyle(NurTheme.gold).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Works in Safari, Chrome, Brave and Arc. Nothing to install.")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
                    Text("Nur reads the page in the frontmost browser window and covers warned or hidden videos and blocked sites itself.")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
                }
            }
            divider
            HStack(spacing: 8) {
                Circle().fill(screen.accessibilityTrusted ? ShieldPalette.certified : ShieldPalette.red).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(screen.accessibilityTrusted ? "Accessibility: allowed" : "Accessibility: not allowed yet")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
                    Text(screen.accessibilityTrusted
                         ? (screen.watchingBrowser.map { "Watching \($0)" } ?? "Waiting for a browser to be in front")
                         : "Turn on Nur in Privacy & Security → Accessibility so it can see the browser.")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
                }
                Spacer()
                Button("Open Accessibility settings") { screen.openAccessibilitySettings() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var extensionConnected: Bool {
        shield.extensionLastSeen.map { Date().timeIntervalSince($0) < 180 } ?? false
    }

    private var statusText: String {
        switch shield.bridgeStatus {
        case .listening:
            if !screen.accessibilityTrusted { return "Needs Accessibility permission" }
            return extensionConnected ? "On · extension connected too" : "On in every browser"
        default: return shield.bridgeStatus.text
        }
    }

    private var statusColor: Color {
        switch shield.bridgeStatus {
        case .listening: return screen.accessibilityTrusted ? ShieldPalette.certified : NurTheme.gold
        case .failed: return ShieldPalette.red
        default: return ShieldPalette.grey
        }
    }

    private var blockLog: some View {
        card {
            if shield.log.isEmpty {
                Text("Nothing blocked yet.").font(.system(size: 12.5, design: .rounded)).foregroundStyle(NurTheme.muted)
            } else {
                HStack {
                    Text("\(shield.blocksToday) today · \(shield.log.count) total")
                        .font(.system(size: 11.5, design: .rounded)).foregroundStyle(NurTheme.muted)
                    Spacer()
                    Button("Clear") { shield.clearLog() }.buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.gold)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(shield.log.prefix(40)) { e in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: e.kind == .blockedSite ? "globe" : e.kind == .warnedVideo ? "exclamationmark.bubble" : "play.rectangle")
                                .foregroundStyle(NurTheme.gold).frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.title ?? e.url ?? "Blocked")
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded)).foregroundStyle(NurTheme.cream).lineLimit(1)
                                Text("\(e.kind == .blockedSite ? "Site" : e.kind == .warnedVideo ? "Warned" : "Video")\(e.location.map { " · \($0)" } ?? "")\(e.source.map { " · \($0)" } ?? "") · \(e.reason)")
                                    .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted).lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Text(e.date, format: .relative(presentation: .named))
                                .font(.system(size: 10.5, design: .rounded)).foregroundStyle(NurTheme.muted)
                        }
                    }
                }
            }
        }
    }

    private var installCard: some View {
        card {
            let folder = ShieldController.extensionFolder
            VStack(alignment: .leading, spacing: 6) {
                step(1, "Open Chrome and go to chrome://extensions")
                step(2, "Turn on Developer mode (top right)")
                step(3, "Click Load unpacked and choose the extension folder below")
                step(4, "Pin Nur Shield; its popup shows \"Connected to Nur\" while this app runs")
            }
            HStack(spacing: 8) {
                Text(folder?.path ?? "extension folder not found (it sits next to Package.swift)")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(NurTheme.cream)
                    .lineLimit(2).textSelection(.enabled)
                Spacer()
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(ShieldPalette.bg))
            HStack {
                Button("Reveal in Finder") {
                    if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
                .disabled(folder == nil)
                Button(copied ? "Copied" : "Copy chrome://extensions") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("chrome://extensions", forType: .string)
                    copied = true
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(NurTheme.ink)
                .frame(width: 18, height: 18).background(Circle().fill(NurTheme.gold))
            Text(text).font(.system(size: 12.5, design: .rounded)).foregroundStyle(NurTheme.cream)
        }
    }

    private func domainEditor(title: String, placeholder: String, text: Binding<String>, items: [String], symbol: String,
                              add: @escaping (String) -> String?, remove: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
            HStack {
                TextField(placeholder, text: text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submit(text, add) }
                Button("Add") { submit(text, add) }.disabled(text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            chips(items, symbol: symbol, remove: remove)
        }
    }

    private var channelEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Trusted YouTube channels").font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
            HStack {
                TextField("Channel name", text: $newChannel).textFieldStyle(.roundedBorder).onSubmit(addChannel)
                Button("Add", action: addChannel).disabled(newChannel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            chips(shield.settings.allowedChannels, symbol: "person.crop.circle.badge.checkmark") { name in
                shield.update { $0.allowedChannels.removeAll { $0 == name } }
            }
        }
    }

    private func addChannel() {
        let n = newChannel.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        shield.update { if !$0.allowedChannels.contains(n) { $0.allowedChannels.append(n) } }
        newChannel = ""
    }

    private func submit(_ text: Binding<String>, _ add: (String) -> String?) {
        let raw = text.wrappedValue
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if add(raw) != nil { text.wrappedValue = ""; inputError = nil } else { inputError = "\"\(raw)\" doesn't look like a website address." }
    }

    @ViewBuilder private func chips(_ items: [String], symbol: String, remove: @escaping (String) -> Void) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items, id: \.self) { item in
                    HStack(spacing: 6) {
                        Image(systemName: symbol).foregroundStyle(NurTheme.gold).font(.system(size: 11))
                        Text(item).font(.system(size: 12, design: .rounded)).foregroundStyle(NurTheme.cream)
                        Spacer()
                        Button { remove(item) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(NurTheme.muted).help("Remove \(item)")
                    }
                }
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 11, weight: .bold, design: .rounded)).tracking(0.8).foregroundStyle(NurTheme.gold)
            .padding(.top, 4)
    }

    private func rowLabel(_ title: String, _ subtitle: String, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(NurTheme.gold).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
                Text(subtitle).font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
            }
        }
    }

    private var divider: some View { Rectangle().fill(ShieldPalette.line).frame(height: 1) }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ShieldPalette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ShieldPalette.line, lineWidth: 1))
    }
}

/// Settings → Shield → Halal radar: pop up while browsing restaurants, and the sites the user muted.
struct HalalRadarSettings: View {
    @AppStorage(HalalRadar.enabledKey) private var enabled = true
    @State private var muted: [String] = HalalRadar.shared.mutedHosts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(get: { enabled }, set: { enabled = $0; HalalRadar.shared.enabled = $0 })) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "fork.knife.circle.fill").foregroundStyle(NurTheme.gold).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pop up on restaurant pages").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.cream)
                            Text("When you open a restaurant on Google Maps, OpenTable, Deliveroo, Uber Eats, Just Eat, Tripadvisor or its own website, Nur checks it and tells you if it might not be halal.")
                                .font(.system(size: 11, design: .rounded)).foregroundStyle(NurTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .toggleStyle(.switch).tint(NurTheme.gold)
                if !muted.isEmpty {
                    Text("Not checked on:").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.muted)
                    ForEach(muted, id: \.self) { host in
                        HStack {
                            Text(host).font(.system(size: 12, design: .rounded)).foregroundStyle(NurTheme.cream)
                            Spacer()
                            Button("Check again") {
                                HalalRadar.shared.unmute(host: host)
                                muted = HalalRadar.shared.mutedHosts
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ShieldPalette.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ShieldPalette.line, lineWidth: 1))
        .onAppear { muted = HalalRadar.shared.mutedHosts }
    }
}
