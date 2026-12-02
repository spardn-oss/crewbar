import AppKit
import SwiftUI

/// Menu bar → Settings…: every switch writes ~/.crewbar/config.json at once, and the config watcher
/// applies it to the bar in place, so the bar itself is the live preview. Keys this window doesn't
/// show are kept as they are.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 520),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "CrewBar Settings"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(model: SettingsModel()))
            w.center()
            w.delegate = self
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window = nil }   // fresh values next time
}

final class SettingsModel: ObservableObject {
    private static var url: URL { Config.directory.appendingPathComponent("config.json") }
    private var json: [String: Any]
    let config: Config

    init() {
        json = (try? Data(contentsOf: Self.url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        config = Config.load()
    }

    func set(_ key: String, _ value: Any) {
        objectWillChange.send()
        // Re-read first, so a change made elsewhere since the window opened isn't undone; a file
        // that doesn't parse (a typo) is left alone rather than replaced.
        if let data = try? Data(contentsOf: Self.url) {
            guard let fresh = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                NSSound.beep(); return
            }
            json = fresh
        }
        json[key] = value
        try? FileManager.default.createDirectory(at: Config.directory, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Self.url, options: .atomic)
        }
    }

    func bool(_ key: String, _ fallback: Bool) -> Binding<Bool> {
        Binding(get: { self.json[key] as? Bool ?? fallback }, set: { self.set(key, $0) })
    }

    /// One slash command per line, as the shortcut buttons.
    var skillsText: Binding<String> {
        Binding(get: {
            (self.json["skills"] as? [Any])?.compactMap { ($0 as? String) ?? (($0 as? [String: Any])?["send"] as? String) }
                .joined(separator: "\n") ?? self.config.skills.map(\.send).joined(separator: "\n")
        }, set: { text in
            // Objects (with a title, icon, colour) the person set up by hand stay as they were.
            let old = (self.json["skills"] as? [Any]) ?? []
            let byCommand = Dictionary(old.compactMap { o -> (String, Any)? in
                if let s = o as? String { return (s, s) }
                if let d = o as? [String: Any], let s = d["send"] as? String { return (s, d) }
                return nil
            }, uniquingKeysWith: { a, _ in a })
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            self.set("skills", lines.map { byCommand[$0] ?? $0 })
        })
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var skills = ""

    var body: some View {
        let c = model.config
        Form {
            Section(header: Text("General")) {
                Toggle("Minimal mode (still characters, no effects)", isOn: model.bool("minimal", c.minimal))
                Toggle("Floating strip above the Dock", isOn: model.bool("strip", FloatingStrip.isOn))
                Toggle("Crew in every app (Excel, video, mail…)", isOn: model.bool("everyday", c.everyday))
            }
            Section(header: Text("Crew")) {
                Toggle("Sonu at the end of the bar", isOn: model.bool("controlStrip", c.controlStrip))
                Toggle("Sonu dresses for the weather", isOn: model.bool("weather", c.weather))
                Toggle("Messenger alerts (unread counts only)", isOn: model.bool("messengers", c.messengers))
                Toggle("Meetings from Calendar", isOn: model.bool("meetings", c.meetings))
            }
            Section(header: Text("Claude Code")) {
                Toggle("Usage on the bar", isOn: model.bool("showUsage", c.showUsage))
                Toggle("Claude bar in every app while Claude works", isOn: model.bool("claudeEverywhere", c.claudeEverywhere))
                Toggle("Notifications", isOn: model.bool("notify", c.notify))
            }
            Section(header: Text("Buttons"), footer: Text("One command per line, saved when you press Save").font(.caption)) {
                TextEditor(text: $skills).font(.system(.body, design: .monospaced)).frame(height: 72)
                Button("Save buttons") { model.skillsText.wrappedValue = skills }
            }
            Text("Most changes show on the bar at once. Strip, Sonu, weather, messengers, meetings and notifications restart CrewBar for a second")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { skills = model.skillsText.wrappedValue }
    }
}
