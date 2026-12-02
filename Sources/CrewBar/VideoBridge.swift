import AppKit

/// Reads and sets the playing video's real time and speed, for the seek dial. Three ways, best first:
///  1. macOS's own Now Playing service (what the Mac's own scrubber uses), through the bundled
///     helper (third_party/mediaremote-adapter, run by /usr/bin/perl). Any player that reports to
///     Now Playing: YouTube and the rest in Chrome, Safari, QuickTime, IINA… No setting needed.
///     Reads and seeks; speed only where the player allows it (Chrome doesn't).
///  2. A line of JavaScript on the page's <video> (browsers), when "Allow JavaScript from Apple
///     Events" is on: speed in Chrome, and full-screen state. Netflix seeks through its own player.
///  3. Otherwise nil / false, and the dial falls back to the player's keys.
/// One call at a time on a background queue; answers come back on the main thread.
enum VideoBridge {
    struct State { var time: Double; var duration: Double; var rate: Double; var paused = false; var fullScreen = false; var title: String? = nil }

    private static let queue = DispatchQueue(label: "dev.crewbar.video", qos: .userInitiated)
    static let chromium: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser"]

    /// The bundled Now Playing helper (script, framework), if this build has it.
    static let adapter: (script: String, framework: String)? = {
        guard let r = Bundle.main.resourcePath else { return nil }
        let s = r + "/mediaremote-adapter.pl", f = r + "/MediaRemoteAdapter.framework"
        return FileManager.default.fileExists(atPath: s) && FileManager.default.fileExists(atPath: f) ? (s, f) : nil
    }()

    static func supports(_ app: String) -> Bool {
        adapter != nil || chromium.contains(app) || app == "com.apple.Safari" || app == "com.apple.QuickTimePlayerX"
    }

    /// The browser said its "Allow JavaScript from Apple Events" setting is off (Chrome error 12).
    private(set) static var jsOff = false

    static func read(_ app: String, done: @escaping (State?) -> Void) {
        call(read: true, {
            guard var s = nowPlaying(app) ?? jsState(app) else { return nil }
            // Netflix tells macOS only "Netflix": the film's name is on the page (needs the browser setting).
            if s.title == nil || s.title == "Netflix", !jsOff,
               let t = script(app, js: "(function(){var e=document.querySelector('[data-uia=\"video-title\"]');return e?e.innerText.replace(/\\n/g,' · '):''})()", qt: ""),
               !t.isEmpty { s.title = t }
            return s
        }, done: done)
    }

    static func seek(_ app: String, to t: Double, done: ((Bool) -> Void)? = nil) {
        call(read: false, {
            if adapter != nil, runAdapter(["seek", String(Int(max(0, t) * 1_000_000))]) != nil { return true }
            let s = String(format: "%.2f", max(0, t))
            // Netflix's own player seeks in ms; elsewhere the <video> element itself.
            return script(app, js: "(function(){var v=document.querySelector('video');if(!v)return '';if(location.host.indexOf('netflix')>=0){try{var a=netflix.appContext.state.playerApp.getAPI().videoPlayer;a.getVideoPlayerBySessionId(a.getAllPlayerSessionIds()[0]).seek(\(s)*1000);return 'ok'}catch(e){}}v.currentTime=\(s);return 'ok'})()",
                          qt: "tell application id \"com.apple.QuickTimePlayerX\" to set current time of front document to \(s)\nreturn \"ok\"") == "ok"
        }, done: { done?($0) })
    }

    /// Speed: the page's <video> first (Chrome refuses speed from Now Playing), then Now Playing.
    static func setRate(_ app: String, _ r: Double, done: ((Bool) -> Void)? = nil) {
        let s = String(format: "%.2f", r)
        call(read: false, {
            if script(app, js: "(function(){var v=document.querySelector('video');if(!v)return '';v.playbackRate=\(s);return 'ok'})()",
                      qt: "tell application id \"com.apple.QuickTimePlayerX\" to set rate of front document to \(s)\nreturn \"ok\"") == "ok" { return true }
            guard adapter != nil, runAdapter(["speed", s]) != nil else { return false }
            // Only true if the player really changed speed.
            return abs((nowPlaying(app)?.rate ?? 0) - r) < 0.01
        }, done: { done?($0) })
    }

    // MARK: Now Playing helper

    /// What macOS says the app is playing (by bundle id, or its parent app's).
    private static func nowPlaying(_ app: String) -> State? {
        guard adapter != nil, let data = runAdapter(["get", "--now", "--no-artwork", "--bundle-id=\(app)"]),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], let d = list.first,
              let duration = d["duration"] as? Double, duration > 0 else { return nil }
        let playing = d["playing"] as? Bool ?? false
        let rate = d["playbackRate"] as? Double ?? 0
        let time = d["elapsedTimeNow"] as? Double ?? d["elapsedTime"] as? Double ?? 0
        return State(time: time, duration: duration, rate: playing && rate > 0 ? rate : 1, paused: !playing,
                     title: (d["title"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    /// Runs the helper with fixed arguments (our numbers and the front app's bundle id); its output, or nil.
    private static func runAdapter(_ args: [String]) -> Data? {
        guard let a = adapter else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [a.script, a.framework] + args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // Give up after 3 s, so a stuck helper can't hold the dial.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    // MARK: Page JavaScript / QuickTime

    private static func jsState(_ app: String) -> State? {
        let out = script(app, js: "(function(){var v=document.querySelector('video');if(!v||!isFinite(v.duration))return '';return v.currentTime+'|'+v.duration+'|'+v.playbackRate+'|'+(v.paused?1:0)+'|'+(document.fullscreenElement?1:0)})()",
                         qt: "tell application id \"com.apple.QuickTimePlayerX\" to tell front document to return ((current time as text) & \"|\" & (duration as text) & \"|\" & (rate as text) & \"|\" & (playing as text))")
        let parts = (out ?? "").split(separator: "|").map(String.init)
        let p = parts.prefix(3).compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        guard p.count == 3, p[1] > 0 else { return nil }
        // Chrome: "1" = paused; QuickTime: "playing" true/false (and rate 0 when paused).
        let paused = parts.count > 3 && (parts[3] == "1" || parts[3] == "false") || p[2] == 0
        return State(time: p[0], duration: p[1], rate: p[2] == 0 ? 1 : p[2], paused: paused, fullScreen: parts.count > 4 && parts[4] == "1")
    }

    /// Our own fixed scripts with numbers only, never text from a page. Runs on the queue.
    private static func script(_ app: String, js: String, qt: String) -> String? {
        let source: String
        if chromium.contains(app) {
            source = "tell application id \"\(app)\" to execute active tab of front window javascript \"\(js)\""
        } else if app == "com.apple.Safari" {
            source = "tell application id \"com.apple.Safari\" to do JavaScript \"\(js)\" in current tab of front window"
        } else if app == "com.apple.QuickTimePlayerX" {
            source = qt
        } else { return nil }
        var err: NSDictionary?
        // Give up after 2 s, so a hung browser can't hold the dial.
        let out = NSAppleScript(source: "with timeout of 2 seconds\n" + source + "\nend timeout")?.executeAndReturnError(&err).stringValue
        let off = (err?[NSAppleScript.errorMessage] as? String)?.contains("JavaScript") == true
        DispatchQueue.main.async { jsOff = off }
        return err == nil ? out : nil
    }

    // MARK: One at a time

    // A slow player can't pile calls up: reads are skipped while one is out; for seeks
    // and speed only the newest waits.
    private static var busy = false
    private static var waiting: (() -> Void)?

    private static func call<T>(read: Bool, _ work: @escaping () -> T, done: @escaping (T) -> Void) {
        if busy {
            if !read { waiting = { call(read: read, work, done: done) } }
            return
        }
        busy = true
        queue.async {
            let result = work()
            DispatchQueue.main.async {
                busy = false
                done(result)
                if let next = waiting { waiting = nil; next() }
            }
        }
    }
}
