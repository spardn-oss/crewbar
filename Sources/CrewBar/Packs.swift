import AppKit

/// A Touch Bar layout for one everyday app: its buttons and the Clawd mood
/// that goes with it. Buttons press the app's own keyboard shortcuts, so
/// they need nothing beyond the Accessibility permission CrewBar already has.
///
/// Shortcuts come from each app's / site's published shortcut list.
/// shortcut: they're US-layout key codes and the defaults of each app;
/// if an app changes a shortcut, update the table here.
struct AppPack: Equatable {
    enum Kind: String, CaseIterable { case video, excel, outlook, whatsapp, teams, settings, instagram, sheets, gmail, auto }

    enum Action: Equatable {
        case keys(String)                 // e.g. "cmd+shift+t"
        case media(KeySender.MediaKey)    // play/pause, volume
        case open(String)                 // a URL, e.g. a System Settings pane
        case flip                         // swap to the pack's other page (Excel: fn → F1–F12)
        case seek(back: String, fwd: String, secs: Int)   // the seek dial: the player's own back / forward keys
    }

    struct Button: Equatable {
        var title: String
        var symbol: String
        var action: Action
        var tint: String? = nil
    }

    var kind: Kind
    var name: String           // shown next to Clawd, e.g. "Netflix"
    var mood: ClawdView.Mood
    var buttons: [Button]
    var logo: NSImage? = nil   // the automatic pack: the app's or site's own logo
    var page2: [Button]? = nil // a second page of buttons, shown by a .flip button

    static let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "org.mozilla.firefox", "com.operasoftware.Opera",
    ]
    static let videoApps: [String: String] = [
        "com.apple.QuickTimePlayerX": "QuickTime", "org.videolan.vlc": "VLC", "com.colliderli.iina": "IINA",
        "com.apple.TV": "TV", "com.amazon.aiv.AIVApp": "Prime Video",
    ]
    /// Page-title keywords (lowercased) → display name.
    static let videoSites: [(String, String)] = [
        ("netflix", "Netflix"), ("prime video", "Prime Video"), ("youtube", "YouTube"),
        ("hotstar", "Hotstar"), ("jiocinema", "JioCinema"), ("sonyliv", "SonyLIV"), ("zee5", "ZEE5"),
        ("disney+", "Disney+"), ("hulu", "Hulu"), ("crunchyroll", "Crunchyroll"), ("twitch", "Twitch"),
        ("vimeo", "Vimeo"), ("mx player", "MX Player"), ("apple tv", "Apple TV"),
    ]

    /// Which pack fits the frontmost app. `title` is the focused window's
    /// title (only needed for browsers). Returns nil for apps without a pack.
    static func match(bundleID: String, title: String?, host: String? = nil, enabled: Set<Kind> = Set(Kind.allCases)) -> AppPack? {
        let pack: AppPack?
        switch bundleID {
        case "com.microsoft.Excel": pack = excel
        case "com.microsoft.Outlook": pack = outlook
        case "net.whatsapp.WhatsApp", "desktop.WhatsApp": pack = whatsapp
        case "com.microsoft.teams2", "com.microsoft.teams": pack = teams
        case "com.apple.systempreferences": pack = settings
        case "com.burbn.instagram": pack = instagram
        case let id where videoApps[id] != nil: pack = video(name: videoApps[id]!, native: true)
        case let id where browsers.contains(id):
            var t = (title ?? "").lowercased()
            // Window titles end with the browser's name ("… - Google Chrome (Incognito)"): drop it.
            for mark in [" - google chrome", " - brave", " - microsoft", " — mozilla firefox", " - mozilla firefox", " - opera"] {
                if let r = t.range(of: mark, options: .backwards) { t = String(t[..<r.lowerBound]); break }
            }
            // Site names sit at the end of the title ("Inbox (3) - me@x.com - Gmail"), so an
            // email or sheet that mentions Netflix still gets the right pack.
            // Work Gmail ends with "<Company> Mail", so the address decides there.
            pack = t.hasSuffix("gmail") || host == "mail.google.com" ? gmail
                : t.hasSuffix("google sheets") ? sheets
                : t.hasSuffix("instagram") || t.contains("• instagram") ? instagram
                : videoSites.first { t.contains($0.0) }.map { video(name: $0.1, native: false) }
        default: pack = nil
        }
        guard let p = pack, enabled.contains(p.kind) else { return nil }
        return p
    }

    // MARK: - Packs

    static func video(name: String, native: Bool) -> AppPack {
        // YouTube seeks 10 s with j / l (arrows are only 5 s there); most others use the arrows.
        let back = name == "YouTube" ? "j" : "left"
        let fwd = name == "YouTube" ? "l" : "right"
        // Web players use "f"; native apps use the standard macOS full-screen shortcut.
        let full = native ? "cmd+ctrl+f" : "f"
        // One seek dial in place of the −10 / +10 buttons (hold it to switch wheel ↔ push to speed).
        var b: [Button] = [
            Button(title: "", symbol: "", action: .seek(back: back, fwd: fwd, secs: native ? 5 : 10)),
            Button(title: "", symbol: "playpause.fill", action: .media(.playPause), tint: "#e0805c"),
            Button(title: "", symbol: "speaker.wave.1.fill", action: .media(.volumeDown)),
            Button(title: "", symbol: "speaker.wave.3.fill", action: .media(.volumeUp)),
            Button(title: "", symbol: "arrow.up.left.and.arrow.down.right", action: .keys(full)),
        ]
        if name == "Netflix" { b.append(Button(title: "Skip intro", symbol: "forward.end.fill", action: .keys("s"))) }
        if name == "YouTube" {
            b.append(Button(title: "", symbol: "captions.bubble", action: .keys("c")))
            b.append(Button(title: "Next", symbol: "forward.end.fill", action: .keys("shift+n")))
        }
        return AppPack(kind: .video, name: name, mood: .watching, buttons: b)
    }

    static let excel = AppPack(kind: .excel, name: "Excel", mood: .spreadsheet, buttons: [
        Button(title: "fn", symbol: "", action: .flip),
        Button(title: "Sum", symbol: "sum", action: .keys("cmd+shift+t"), tint: "#97c459"),
        Button(title: "Filter", symbol: "line.3.horizontal.decrease", action: .keys("cmd+shift+f")),
        Button(title: "", symbol: "arrow.down.to.line", action: .keys("cmd+d")),
        Button(title: "", symbol: "calendar", action: .keys("ctrl+;")),
        Button(title: "₹ $", symbol: "banknote", action: .keys("ctrl+shift+4")),
        Button(title: "", symbol: "percent", action: .keys("ctrl+shift+5")),
        Button(title: "", symbol: "function", action: .keys("shift+f3")),
    ], page2: fKeys)

    /// fn, then F1–F12. F2 (edit the cell) and F4 (lock $A$1) are the ones Excel people reach for.
    static let fKeys: [Button] = [Button(title: "fn", symbol: "", action: .flip, tint: "#0a84ff")] + (1...12).map { (n: Int) -> Button in
        Button(title: "F\(n)", symbol: "", action: .keys("f\(n)"), tint: n == 2 || n == 4 ? "#97c459" : nil)
    }

    static let outlook = AppPack(kind: .outlook, name: "Outlook", mood: .mailing, buttons: [
        Button(title: "New", symbol: "square.and.pencil", action: .keys("cmd+n"), tint: "#7fc8f0"),
        Button(title: "Reply", symbol: "arrowshape.turn.up.left", action: .keys("cmd+r")),
        Button(title: "All", symbol: "arrowshape.turn.up.left.2", action: .keys("cmd+shift+r")),
        Button(title: "", symbol: "arrowshape.turn.up.right", action: .keys("cmd+j")),
        Button(title: "Archive", symbol: "archivebox", action: .keys("ctrl+e")),
        Button(title: "", symbol: "trash", action: .keys("delete")),
    ])

    static let whatsapp = AppPack(kind: .whatsapp, name: "WhatsApp", mood: .chatting, buttons: [
        Button(title: "New chat", symbol: "square.and.pencil", action: .keys("cmd+n"), tint: "#5dd17a"),
        Button(title: "", symbol: "magnifyingglass", action: .keys("cmd+f")),
        Button(title: "", symbol: "chevron.up", action: .keys("ctrl+shift+tab")),
        Button(title: "", symbol: "chevron.down", action: .keys("ctrl+tab")),
        Button(title: "", symbol: "face.smiling", action: .keys("ctrl+cmd+space")),
        Button(title: "Unread", symbol: "envelope.badge", action: .keys("cmd+shift+u")),
        Button(title: "", symbol: "bell.slash", action: .keys("cmd+shift+m")),
    ])

    // Teams (desktop app) meeting shortcuts; they do nothing outside a call.
    static let teams = AppPack(kind: .teams, name: "Teams", mood: .calling, buttons: [
        Button(title: "Mute", symbol: "mic.slash", action: .keys("cmd+shift+m"), tint: "#7f86e8"),
        Button(title: "", symbol: "video", action: .keys("cmd+shift+o")),
        Button(title: "Hand", symbol: "hand.raised", action: .keys("cmd+shift+k")),
        Button(title: "Leave", symbol: "phone.down.fill", action: .keys("cmd+shift+h"), tint: "#ff5a4f"),
        Button(title: "Share", symbol: "rectangle.on.rectangle", action: .keys("cmd+shift+e")),
        Button(title: "", symbol: "bubble.left", action: .keys("cmd+2")),
    ])

    /// System Settings panes open by URL (macOS 13+).
    static func pane(_ id: String) -> Action { .open("x-apple.systempreferences:" + id) }

    static let settings = AppPack(kind: .settings, name: "Settings", mood: .building, buttons: [
        Button(title: "", symbol: "chevron.left", action: .keys("cmd+[")),
        Button(title: "Search", symbol: "magnifyingglass", action: .keys("cmd+f"), tint: "#ffc83d"),
        Button(title: "", symbol: "wifi", action: pane("com.apple.wifi-settings-extension")),
        Button(title: "", symbol: "dot.radiowaves.left.and.right", action: pane("com.apple.BluetoothSettings")),
        Button(title: "", symbol: "sun.max", action: pane("com.apple.Displays-Settings.extension")),
        Button(title: "", symbol: "speaker.wave.2", action: pane("com.apple.Sound-Settings.extension")),
        Button(title: "", symbol: "battery.75", action: pane("com.apple.Battery-Settings.extension")),
        Button(title: "Update", symbol: "arrow.triangle.2.circlepath", action: pane("com.apple.Software-Update-Settings.extension")),
    ])

    // Instagram on the web has few shortcuts: arrows move through stories and posts.
    // Like / save need a click, so they're left off on purpose.
    static let instagram = AppPack(kind: .instagram, name: "Instagram", mood: .posing, buttons: [
        Button(title: "", symbol: "chevron.left", action: .keys("left")),
        Button(title: "", symbol: "chevron.right", action: .keys("right")),
        Button(title: "", symbol: "chevron.up", action: .keys("pageup")),
        Button(title: "", symbol: "chevron.down", action: .keys("pagedown")),
        Button(title: "Back", symbol: "arrow.uturn.left", action: .keys("cmd+[")),
        Button(title: "", symbol: "arrow.clockwise", action: .keys("cmd+r"), tint: "#ff6fa8"),
    ])

    // From Google's Sheets shortcut list (Mac). There's no official filter shortcut.
    static let sheets = AppPack(kind: .sheets, name: "Sheets", mood: .spreadsheet, buttons: [
        Button(title: "Fill", symbol: "arrow.down.to.line", action: .keys("cmd+d"), tint: "#34a853"),
        Button(title: "", symbol: "calendar", action: .keys("cmd+;")),
        Button(title: "", symbol: "percent", action: .keys("ctrl+shift+5")),
        Button(title: "₹ $", symbol: "banknote", action: .keys("ctrl+shift+4")),
        Button(title: "Row", symbol: "plus.rectangle", action: .keys("cmd+alt+=")),
        Button(title: "", symbol: "text.bubble", action: .keys("cmd+alt+m")),
    ])

    // Gmail's single-key shortcuts; they need "Keyboard shortcuts on" in Gmail's settings.
    static let gmail = AppPack(kind: .gmail, name: "Gmail", mood: .mailing, buttons: [
        Button(title: "Compose", symbol: "square.and.pencil", action: .keys("c"), tint: "#ea4335"),
        Button(title: "Reply", symbol: "arrowshape.turn.up.left", action: .keys("r")),
        Button(title: "", symbol: "arrowshape.turn.up.right", action: .keys("f")),
        Button(title: "", symbol: "archivebox", action: .keys("e")),
        Button(title: "", symbol: "trash", action: .keys("shift+3")),
        Button(title: "", symbol: "chevron.up", action: .keys("k")),
        Button(title: "", symbol: "chevron.down", action: .keys("j")),
    ])

    /// Any other app: Mimi wears its logo; the shortcuts nearly every Mac app shares.
    static func auto(name: String, browser: Bool, logo: NSImage?) -> AppPack {
        let b: [Button] = browser ? [
            Button(title: "", symbol: "chevron.left", action: .keys("cmd+[")),
            Button(title: "", symbol: "chevron.right", action: .keys("cmd+]")),
            Button(title: "", symbol: "arrow.clockwise", action: .keys("cmd+r")),
            Button(title: "", symbol: "magnifyingglass", action: .keys("cmd+f")),
            Button(title: "Tab", symbol: "plus", action: .keys("cmd+t")),
            Button(title: "", symbol: "xmark", action: .keys("cmd+w")),
        ] : [
            Button(title: "", symbol: "magnifyingglass", action: .keys("cmd+f")),
            Button(title: "New", symbol: "plus", action: .keys("cmd+n")),
            Button(title: "", symbol: "arrow.uturn.backward", action: .keys("cmd+z")),
            Button(title: "", symbol: "arrow.uturn.forward", action: .keys("cmd+shift+z")),
            Button(title: "", symbol: "square.and.arrow.down", action: .keys("cmd+s")),
            Button(title: "", symbol: "xmark", action: .keys("cmd+w")),
        ]
        return AppPack(kind: .auto, name: name, mood: .wearing, buttons: b, logo: logo)
    }
}
