import Foundation

/// User-editable settings, loaded from ~/.crewbar/config.json.
/// Everything has a sensible default so the file is optional.
struct Config: Decodable {
    /// A one-tap shortcut button. In config.json either a plain string
    /// ("/simplify") or an object:
    /// { "title": "Review", "send": "/code-review", "icon": "eye", "color": "#7fc8f0" }
    /// `icon` is any SF Symbol name.
    struct Skill: Decodable, Equatable {
        var title: String
        var send: String
        var icon: String?
        var color: String?

        init(title: String, send: String, icon: String? = nil, color: String? = nil) {
            self.title = title; self.send = send; self.icon = icon; self.color = color
        }

        private enum Keys: String, CodingKey { case title, send, icon, color }

        init(from decoder: Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) {
                self.init(title: text, send: text)
                return
            }
            let c = try decoder.container(keyedBy: Keys.self)
            let send = try c.decode(String.self, forKey: .send)
            self.init(title: try c.decodeIfPresent(String.self, forKey: .title) ?? send, send: send,
                      icon: try c.decodeIfPresent(String.self, forKey: .icon),
                      color: try c.decodeIfPresent(String.self, forKey: .color))
        }
    }

    /// Slash commands (or any text) to expose as one-tap shortcut buttons.
    var skills: [Skill] = [
        Skill(title: "Review", send: "/code-review", icon: "eye", color: "#7fc8f0"),
        Skill(title: "Simplify", send: "/simplify", icon: "wand.and.stars", color: "#ffd166"),
        Skill(title: "Init", send: "/init", icon: "sparkles", color: "#97c459"),
    ]

    /// Apps that count as "a terminal running Claude Code". The Touch Bar
    /// only takes over while one of these is frontmost.
    var terminalBundleIDs: [String] = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "co.zeit.hyper",
        // The Claude desktop app is left out on purpose: its permission
        // prompts are cards, not a numbered list, so "1"/"2" would land in
        // the message box. Add "com.anthropic.claudefordesktop" if you want it.
    ]

    /// Show the running token counter for the active session.
    var showUsage: Bool = true


    /// A session that sent nothing for this long (and whose transcript
    /// stopped changing) is treated as gone — covers crashes with no SessionEnd.
    var staleMinutes: Double = 30

    /// Clawd falls asleep after this many quiet minutes.
    var sleepMinutes: Double = 5

    /// Everyday app packs to turn on: "video", "excel", "outlook", "whatsapp",
    /// "teams", "settings", "instagram", "sheets", "gmail", and "auto" (every other app).
    var packs: [String] = AppPack.Kind.allCases.map(\.rawValue)

    /// Battery, CPU, mic, night and focus moods outside Claude Code.
    var everyday: Bool = true

    /// A small Clawd in the Control Strip, visible in every app.
    var controlStrip: Bool = true

    /// Keep the Claude bar up in every app while Claude works, asks, or just finished.
    var claudeEverywhere: Bool = true

    /// macOS notifications: task complete, Claude needs you, Claude is waiting.
    var notify: Bool = true

    /// Only notify "task complete" for turns at least this long (seconds).
    var notifyAfterSeconds: Double = 20

    /// Live plan limits from the usage endpoint Claude Code's /usage uses (unofficial),
    /// when no terminal session has reported them. Reads the Claude Code login read-only.
    var liveUsage: Bool = false

    /// Minimal mode: still characters, no effects, no desktop scene; just the
    /// session, what it's doing and your usage. Menu bar → Minimal mode.
    var minimal: Bool = false

    /// Messengers: when an app's Dock badge goes up (WhatsApp, Mail, Teams…), a character
    /// brings the news over the bar. Only the app and count are read, never messages. Off by default.
    var messengers: Bool = false
    /// Pip brings your next Calendar meeting 10 min and 1 min before, with its join link. Asks for Calendar access.
    var meetings: Bool = false
    /// Sonu dresses for the weather outside (muffler, rain, snow, wind, sun). Sends the Mac's
    /// location, rounded to ~10 km, to open-meteo.com once an hour. Asks for Location access.
    var weather: Bool = false
    /// The bar as a floating strip above the Dock (true / false). Unset: on when this Mac has no Touch Bar.
    var strip: Bool? = nil

    var enabledPacks: Set<AppPack.Kind> { Set(packs.compactMap(AppPack.Kind.init(rawValue:))) }

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".crewbar", isDirectory: true)
    }

    static var socketPath: String {
        directory.appendingPathComponent("crewbar.sock").path
    }

    static func load() -> Config {
        let url = directory.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(Config.self, from: data)
        else {
            return Config()
        }
        return config
    }

    // Let people omit keys they don't care about in config.json.
    private enum CodingKeys: String, CodingKey {
        case skills, terminalBundleIDs, showUsage, staleMinutes, sleepMinutes, packs, everyday, controlStrip, claudeEverywhere, notify, notifyAfterSeconds, liveUsage, minimal, messengers, meetings, weather, strip
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Config()
        skills = try c.decodeIfPresent([Skill].self, forKey: .skills) ?? defaults.skills
        terminalBundleIDs = try c.decodeIfPresent([String].self, forKey: .terminalBundleIDs) ?? defaults.terminalBundleIDs
        showUsage = try c.decodeIfPresent(Bool.self, forKey: .showUsage) ?? defaults.showUsage
        staleMinutes = try c.decodeIfPresent(Double.self, forKey: .staleMinutes) ?? defaults.staleMinutes
        sleepMinutes = try c.decodeIfPresent(Double.self, forKey: .sleepMinutes) ?? defaults.sleepMinutes
        packs = try c.decodeIfPresent([String].self, forKey: .packs) ?? defaults.packs
        everyday = try c.decodeIfPresent(Bool.self, forKey: .everyday) ?? defaults.everyday
        controlStrip = try c.decodeIfPresent(Bool.self, forKey: .controlStrip) ?? defaults.controlStrip
        claudeEverywhere = try c.decodeIfPresent(Bool.self, forKey: .claudeEverywhere) ?? defaults.claudeEverywhere
        notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? defaults.notify
        notifyAfterSeconds = try c.decodeIfPresent(Double.self, forKey: .notifyAfterSeconds) ?? defaults.notifyAfterSeconds
        liveUsage = try c.decodeIfPresent(Bool.self, forKey: .liveUsage) ?? defaults.liveUsage
        minimal = try c.decodeIfPresent(Bool.self, forKey: .minimal) ?? defaults.minimal
        messengers = try c.decodeIfPresent(Bool.self, forKey: .messengers) ?? defaults.messengers
        meetings = try c.decodeIfPresent(Bool.self, forKey: .meetings) ?? defaults.meetings
        weather = try c.decodeIfPresent(Bool.self, forKey: .weather) ?? defaults.weather
        strip = try c.decodeIfPresent(Bool.self, forKey: .strip)
    }
}
