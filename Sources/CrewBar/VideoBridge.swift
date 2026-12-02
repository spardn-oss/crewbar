import AppKit

/// Reads and sets the playing video's real time and speed, for the seek dial.
///  - Browsers (Chrome, Brave, Edge, Arc, Safari): a line of JavaScript on the page's <video>
///    through AppleScript. Needs, once, "Allow JavaScript from Apple Events" in the browser's
///    Developer menu, and macOS asks once to let CrewBar control the browser.
///    Netflix errors on direct time writes, so it seeks through its own player.
///  - QuickTime: its AppleScript `current time` and `rate`.
/// Anything else (or the setting off) returns nil, and the dial falls back to the player's keys.
/// All calls run on one background queue; answers come back on the main thread.
enum VideoBridge {
    struct State { var time: Double; var duration: Double; var rate: Double; var paused = false; var fullScreen = false }

    private static let queue = DispatchQueue(label: "dev.crewbar.video", qos: .userInitiated)
    static let chromium: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser"]

    static func supports(_ app: String) -> Bool { chromium.contains(app) || app == "com.apple.Safari" || app == "com.apple.QuickTimePlayerX" }

    static func read(_ app: String, done: @escaping (State?) -> Void) {
        run(app, js: "(function(){var v=document.querySelector('video');if(!v||!isFinite(v.duration))return '';return v.currentTime+'|'+v.duration+'|'+v.playbackRate+'|'+(v.paused?1:0)+'|'+(document.fullscreenElement?1:0)})()",
            qt: "tell application id \"com.apple.QuickTimePlayerX\" to tell front document to return ((current time as text) & \"|\" & (duration as text) & \"|\" & (rate as text) & \"|\" & (playing as text))", read: true) { out in
            let parts = (out ?? "").split(separator: "|").map(String.init)
            let p = parts.prefix(3).compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
            guard p.count == 3, p[1] > 0 else { done(nil); return }
            // Chrome: "1" = paused; QuickTime: "playing" true/false (and rate 0 when paused).
            let paused = parts.count > 3 && (parts[3] == "1" || parts[3] == "false") || p[2] == 0
            done(State(time: p[0], duration: p[1], rate: p[2] == 0 ? 1 : p[2], paused: paused, fullScreen: parts.count > 4 && parts[4] == "1"))
        }
    }

    static func seek(_ app: String, to t: Double, done: ((Bool) -> Void)? = nil) {
        let s = String(format: "%.2f", max(0, t))
        // Netflix's own player seeks in ms; elsewhere the <video> element itself.
        let js = "(function(){var v=document.querySelector('video');if(!v)return '';if(location.host.indexOf('netflix')>=0){try{var a=netflix.appContext.state.playerApp.getAPI().videoPlayer;a.getVideoPlayerBySessionId(a.getAllPlayerSessionIds()[0]).seek(\(s)*1000);return 'ok'}catch(e){}}v.currentTime=\(s);return 'ok'})()"
        run(app, js: js, qt: "tell application id \"com.apple.QuickTimePlayerX\" to set current time of front document to \(s)\nreturn \"ok\"") { done?($0 == "ok") }
    }

    static func setRate(_ app: String, _ r: Double, done: ((Bool) -> Void)? = nil) {
        let s = String(format: "%.2f", r)
        run(app, js: "(function(){var v=document.querySelector('video');if(!v)return '';v.playbackRate=\(s);return 'ok'})()",
            qt: "tell application id \"com.apple.QuickTimePlayerX\" to set rate of front document to \(s)\nreturn \"ok\"") { done?($0 == "ok") }
    }

    // One call at a time (main thread): a slow browser can't pile calls up. Reads are dropped
    // while one is out; for seeks only the newest waits.
    private static var busy = false
    /// The browser said its "Allow JavaScript from Apple Events" setting is off (Chrome error 12).
    private(set) static var jsOff = false
    private static var waiting: (() -> Void)?

    /// Our own fixed scripts with numbers only, never text from a page.
    private static func run(_ app: String, js: String, qt: String, read: Bool = false, done: @escaping (String?) -> Void) {
        if busy {
            if !read { waiting = { run(app, js: js, qt: qt, done: done) } }   // a read just skips; the next one comes in 3 s
            return
        }
        let source: String
        if chromium.contains(app) {
            source = "tell application id \"\(app)\" to execute active tab of front window javascript \"\(js)\""
        } else if app == "com.apple.Safari" {
            source = "tell application id \"com.apple.Safari\" to do JavaScript \"\(js)\" in current tab of front window"
        } else if app == "com.apple.QuickTimePlayerX" {
            source = qt
        } else { DispatchQueue.main.async { done(nil) }; return }
        busy = true
        queue.async {
            var err: NSDictionary?
            // Give up after 2 s, so a hung browser can't hold the dial.
            let out = NSAppleScript(source: "with timeout of 2 seconds\n" + source + "\nend timeout")?.executeAndReturnError(&err).stringValue
            DispatchQueue.main.async {
                busy = false
                if let e = err { if (e[NSAppleScript.errorMessage] as? String)?.contains("JavaScript") == true { jsOff = true } } else { jsOff = false }
                done(err == nil ? out : nil)
                if let next = waiting { waiting = nil; next() }
            }
        }
    }
}
